import AVFoundation
import StreamProtocol
import SwiftUI

/// What the Mac sees of this device's camera, and what to do about it: from the deck's camera button or the light over the
/// picture, in a popover that a tap beside it closes. One look, then Camera Off, Flip and Mute.
struct CameraPanel: View {
    @ObservedObject var client: StreamClient
    @ObservedObject var camera: DeviceCamera
    /// The laptop: the camera may be on the half that lies flat.
    var laptop = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                Color.black
                if camera.filming { SelfView(session: camera.capture.session, mirrored: !camera.back) } else {
                    VStack(spacing: 6) {
                        Image(systemName: "video.slash.fill").font(.system(size: 22, weight: .medium))
                        Text(CameraPolicy.Copy.isOff).font(.footnote)
                    }
                    .foregroundStyle(.white.opacity(0.7))
                }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityElement()
            .accessibilityLabel(camera.filming ? "What your Mac sees" : CameraPolicy.Copy.isOff)

            Text(CameraPolicy.Copy.using(app: camera.app, microphone: client.micHeard))
                .font(.subheadline.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
            if let note = camera.trouble ?? (laptop && camera.filming && !camera.back ? CameraPolicy.Copy.turnAround : nil) {
                Text(note).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                button(camera.off ? "video.fill" : "video.slash.fill", camera.off ? CameraPolicy.Copy.on : CameraPolicy.Copy.off, shown: camera.off ? "Camera On" : "Camera Off", lit: camera.off) { camera.turn(off: !camera.off) }
                button("arrow.triangle.2.circlepath.camera.fill", CameraPolicy.Copy.flip, shown: "Flip") { camera.flip() }.disabled(camera.off)
                if client.micHeard {
                    button(client.micMuted ? "mic.fill" : "mic.slash.fill", MicrophonePolicy.Copy.mute(muted: client.micMuted), shown: client.micMuted ? CameraPolicy.Copy.unmute : CameraPolicy.Copy.mute, lit: client.micMuted) { client.setMicrophoneMuted(!client.micMuted) }
                }
            }
        }
        .padding(16)
        .frame(width: 320)
        .presentationCompactAdaptation(.popover)
        // The call ended: nothing left to show.
        .onChange(of: camera.held) { _, held in if !held { dismiss() } }
    }

    @Environment(\.dismiss) private var dismiss

    private func button(_ symbol: String, _ label: String, shown: String, lit: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).frame(height: 20)
                Text(shown).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(lit ? AnyShapeStyle(.black) : AnyShapeStyle(.primary))
            .background(lit ? AnyShapeStyle(.white) : AnyShapeStyle(.primary.opacity(0.1)), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The camera's own picture, as in a mirror.
private struct SelfView: UIViewRepresentable {
    let session: AVCaptureSession
    let mirrored: Bool

    final class Layer: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        private var turning: AVCaptureDevice.RotationCoordinator?, watch: NSKeyValueObservation?

        func follow(mirrored: Bool) {
            guard let device = preview.connection?.inputPorts.first.flatMap({ $0.input as? AVCaptureDeviceInput })?.device, turning?.device !== device else { return }
            let t = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: preview)
            turning = t
            watch = t.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] t, _ in
                let angle = t.videoRotationAngleForHorizonLevelPreview
                DispatchQueue.main.async {
                    guard let c = self?.preview.connection else { return }
                    if c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle }
                    c.automaticallyAdjustsVideoMirroring = false
                    if c.isVideoMirroringSupported { c.isVideoMirrored = mirrored }
                }
            }
        }
        override func layoutSubviews() { super.layoutSubviews(); follow(mirrored: true) }
    }

    func makeUIView(context: Context) -> Layer {
        let v = Layer()
        v.preview.session = session
        v.preview.videoGravity = .resizeAspectFill
        return v
    }
    func updateUIView(_ v: Layer, context: Context) {
        v.follow(mirrored: mirrored)
        // The camera's own connection comes with the session's next turn, after a flip or at the start.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { v.follow(mirrored: mirrored) }
    }
}

/// The button while an app on the Mac watches, wherever it stands: orange while the camera films.
struct CameraButton<Label: View>: View {
    @ObservedObject var client: StreamClient
    @ObservedObject var camera: DeviceCamera
    var laptop = false
    @ViewBuilder let label: () -> Label
    @State private var open = false

    var body: some View {
        Button { open = true } label: { label() }
            .accessibilityLabel(CameraPolicy.Copy.button)
            .accessibilityValue(camera.off ? CameraPolicy.Copy.isOff : "On")
            .accessibilityHint(CameraPolicy.Copy.buttonHint)
            .popover(isPresented: $open) { CameraPanel(client: client, camera: camera, laptop: laptop) }
    }
}
