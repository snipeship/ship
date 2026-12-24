import AVFoundation
import CoreMedia
import Foundation

/// The device's camera while an app on the Mac watches it (docs/iphone-mic-camera-plan.md §2): one capture session on a queue of
/// its own, always 16:9 however the device is held where the sensor can (a square one gives a wide picture upright too), 720p
/// at 30, upright, never mirrored: the Mac's apps mirror their own self-view. It never touches the app's sound, asks for no
/// background, and says what iOS does to it.
final class CameraCapture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum Trouble: Equatable { case none, busy, hot, missing }

    let session = AVCaptureSession()
    /// Each picture and its time on the host's clock, on `pictures`.
    var onPicture: ((CVPixelBuffer, CMTime) -> Void)?
    /// On the main thread.
    var onTrouble: ((Trouble) -> Void)?

    private let queue = DispatchQueue(label: "sill.camera.session", qos: .userInitiated)
    private let output = AVCaptureVideoDataOutput()
    private var input: AVCaptureDeviceInput?
    private var turning: AVCaptureDevice.RotationCoordinator?
    private var watches: [NSKeyValueObservation] = [], notes: [NSObjectProtocol] = []
    private var on = false, back = false

    init(pictures: DispatchQueue) {
        super.init()
        session.automaticallyConfiguresApplicationAudioSession = false
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: pictures)
        let c = NotificationCenter.default
        notes = [
            c.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: .main) { [weak self] n in
                switch (n.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int).flatMap(AVCaptureSession.InterruptionReason.init) {
                case .videoDeviceNotAvailableInBackground?: break           // the rule knows of it already
                case .videoDeviceNotAvailableDueToSystemPressure?: self?.onTrouble?(.hot)
                default: self?.onTrouble?(.busy)
                }
            },
            c.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: .main) { [weak self] _ in self?.onTrouble?(.none) },
            c.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { [weak self] _ in
                self?.queue.asyncAfter(deadline: .now() + 0.5) { [weak self] in if let self, on, !session.isRunning { session.startRunning() } }
            },
        ]
    }

    deinit { notes.forEach(NotificationCenter.default.removeObserver); watches.forEach { $0.invalidate() } }

    func start(back wanted: Bool) {
        queue.async { [self] in
            if input == nil || back != wanted { open(wanted) }
            on = input != nil
            if on, !session.isRunning { session.startRunning() }
        }
    }

    func stop() {
        queue.async { [self] in
            on = false
            if session.isRunning { session.stopRunning() }
        }
    }

    /// The front camera is the one iOS calls so: on a Duo it follows the fold.
    private static func camera(back: Bool) -> AVCaptureDevice? {
        AVCaptureDevice.DiscoverySession(deviceTypes: back ? [.builtInWideAngleCamera] : [.builtInUltraWideCamera, .builtInWideAngleCamera], mediaType: .video, position: back ? .back : .front).devices.first
    }

    private func open(_ wanted: Bool) {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if let input { session.removeInput(input) }
        input = nil; turning = nil
        watches.forEach { $0.invalidate() }
        watches = []
        back = wanted
        session.sessionPreset = .inputPriority
        guard let camera = Self.camera(back: wanted), let made = try? AVCaptureDeviceInput(device: camera), session.canAddInput(made) else {
            DispatchQueue.main.async { self.onTrouble?(.missing) }
            return
        }
        session.addInput(made)
        input = made
        if session.outputs.isEmpty, session.canAddOutput(output) { session.addOutput(output) }
        choose(camera)
        let t = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: nil)
        turning = t
        turn(camera, t.videoRotationAngleForHorizonLevelCapture)
        watches = [t.observe(\.videoRotationAngleForHorizonLevelCapture, options: .new) { [weak self] t, _ in
            let angle = t.videoRotationAngleForHorizonLevelCapture
            self?.queue.async { [weak self] in if let self, self.turning === t { self.turn(camera, angle) } }
        }]
    }

    private static func runs(_ f: AVCaptureDevice.Format) -> Bool { f.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 30 && $0.maxFrameRate >= 30 } }

    /// The smallest format that has 720 lines: one whose shape can be chosen first, then a 16:9 one.
    private func choose(_ camera: AVCaptureDevice) {
        func size(_ f: AVCaptureDevice.Format) -> CMVideoDimensions { CMVideoFormatDescriptionGetDimensions(f.formatDescription) }
        let fits = camera.formats.filter { Self.runs($0) && size($0).width >= 1280 && size($0).height >= 720 }
        let range = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        func best(_ l: [AVCaptureDevice.Format]) -> AVCaptureDevice.Format? {
            l.min { a, b in
                let x = Int(size(a).width) * Int(size(a).height), y = Int(size(b).width) * Int(size(b).height)
                return x != y ? x < y : CMFormatDescriptionGetMediaSubType(a.formatDescription) == range && CMFormatDescriptionGetMediaSubType(b.formatDescription) != range
            }
        }
        var shaped: AVCaptureDevice.Format?
        if #available(iOS 26.0, *) { shaped = best(fits.filter { $0.supportedDynamicAspectRatios.contains(.ratio16x9) }) }
        guard let f = shaped ?? best(fits.filter { Int(size($0).width) * 9 == Int(size($0).height) * 16 }) ?? best(fits), (try? camera.lockForConfiguration()) != nil else { return }
        camera.activeFormat = f
        camera.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
        // Down to 24 in the dark, for the light.
        camera.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: f.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 24 && $0.maxFrameRate >= 30 } ? 24 : 30)
        camera.unlockForConfiguration()
    }

    /// The picture upright, and wide once it is.
    private func turn(_ camera: AVCaptureDevice, _ angle: CGFloat) {
        guard let c = output.connection(with: .video) else { return }
        c.automaticallyAdjustsVideoMirroring = false
        if c.isVideoMirroringSupported { c.isVideoMirrored = false }
        if c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle }
        if #available(iOS 26.0, *) {
            let sideways = Int(angle) % 180 != 0
            let shape: AVCaptureDevice.AspectRatio = sideways ? .ratio9x16 : .ratio16x9
            guard camera.activeFormat.supportedDynamicAspectRatios.contains(shape), camera.dynamicAspectRatio != shape, (try? camera.lockForConfiguration()) != nil else { return }
            camera.setDynamicAspectRatio(shape, completionHandler: nil)
            camera.unlockForConfiguration()
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let image = CMSampleBufferGetImageBuffer(sample) else { return }
        onPicture?(image, CMSampleBufferGetPresentationTimeStamp(sample))
    }
}
