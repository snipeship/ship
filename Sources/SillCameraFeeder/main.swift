import CoreMedia
import CoreMediaIO
import Foundation
import StreamProtocol
import VideoToolbox

// The program between Ship and Ship Camera (docs/iphone-mic-camera-plan.md §2): it takes the camera's pictures from Ship on
// its standard input, decodes them, and feeds them to the camera's sink; and it tells Ship which apps watch. A program of its
// own because CoreMediaIO's list of cameras goes stale in a long-lived one, and its calls can hang: Ship starts it again.
//
//   in    a type byte, a length (u32), and: 1 a key picture, 2 a picture (CameraPicture), 3 a card's name, empty for none
//   out   a line of JSON each: {"apps": [names]} when it changes, {"alive": n} every two seconds, {"bad": 1} for a picture
//         that could not be shown
//   exit  0 when Ship closes the input; 3 with no Ship Camera on this Mac, or once it goes
//
// `--test DIR`: no camera. DIR/app (0 or 1) says whether an app watches; DIR/shown.txt gets a line for each picture shown.

let queue = DispatchQueue(label: "feed", qos: .userInteractive)
let out = FileHandle.standardOutput
func say(_ j: [String: Any]) {
    guard var d = try? JSONSerialization.data(withJSONObject: j) else { return }
    d.append(10)
    do { try out.write(contentsOf: d) } catch { exit(0) }
}

// MARK: Where the pictures go

protocol Sink: AnyObject {
    /// The apps that watch, by name; nil once the camera is gone.
    func apps() -> [String]?
    func start() -> Bool
    func stop()
    func show(_ image: CVPixelBuffer, picture: Bool)
}

/// CoreMediaIO's C API: asks for no camera permission.
final class CameraSink: Sink {
    private let device: CMIOObjectID, stream: CMIOObjectID
    private var pictures: CMSimpleQueue?
    static let uid = "7C1E6B52-0E0B-4B0C-9F66-2D7A5E0C5A01"
    private static let demand = 0x5369_6C44                                     // 'SilD'

    private static func address(_ s: Int) -> CMIOObjectPropertyAddress {
        .init(mSelector: UInt32(s), mScope: UInt32(kCMIOObjectPropertyScopeGlobal), mElement: UInt32(kCMIOObjectPropertyElementMain))
    }
    private static func ids(_ o: CMIOObjectID, _ s: Int) -> [CMIOObjectID] {
        var a = address(s), n: UInt32 = 0, used: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(o, &a, 0, nil, &n) == 0, n > 0 else { return [] }
        var l = [CMIOObjectID](repeating: 0, count: Int(n) / 4)
        return CMIOObjectGetPropertyData(o, &a, 0, nil, n, &used, &l) == 0 ? l : []
    }
    private static func number(_ o: CMIOObjectID, _ s: Int) -> UInt32? {
        var a = address(s), used: UInt32 = 0, v: UInt32 = 0
        return CMIOObjectGetPropertyData(o, &a, 0, nil, 4, &used, &v) == 0 ? v : nil
    }
    private static func text(_ o: CMIOObjectID, _ s: Int) -> String? {
        var a = address(s), used: UInt32 = 0
        var v: Unmanaged<CFString>?
        return withUnsafeMutablePointer(to: &v) { CMIOObjectGetPropertyData(o, &a, 0, nil, 8, &used, $0) } == 0 ? v?.takeRetainedValue() as String? : nil
    }

    init?(changed: @escaping () -> Void) {
        guard let d = Self.ids(CMIOObjectID(kCMIOObjectSystemObject), kCMIOHardwarePropertyDevices)
            .first(where: { Self.text($0, kCMIODevicePropertyDeviceUID)?.uppercased() == Self.uid }),
            // The one that takes pictures: 1 is a stream into the device, by CoreMediaIO's own word.
            let s = Self.ids(d, kCMIODevicePropertyStreams).first(where: { Self.number($0, kCMIOStreamPropertyDirection) == 0 }) else { return nil }
        device = d; stream = s
        var a = Self.address(Self.demand)
        CMIOObjectAddPropertyListenerBlock(d, &a, queue) { _, _ in changed() }
    }

    func apps() -> [String]? {
        guard let t = Self.text(device, Self.demand) else { return nil }
        return t.split(separator: ",").compactMap { Int32($0) }.map(Self.name)
    }

    /// The app a person knows, for the process that watches.
    static func name(_ pid: Int32) -> String {
        var b = [UInt8](repeating: 0, count: 4096)
        let n = proc_pidpath(pid, &b, 4096)
        return CameraAppName.of(path: n > 0 ? String(decoding: b.prefix(Int(n)), as: UTF8.self) : "")
    }

    func start() -> Bool {
        var q: Unmanaged<CMSimpleQueue>?
        guard CMIOStreamCopyBufferQueue(stream, { _, _, _ in }, nil, &q) == 0, let q else { return false }
        pictures = q.takeRetainedValue()
        guard CMIODeviceStartStream(device, stream) == 0 else { pictures = nil; return false }
        return true
    }
    func stop() {
        guard pictures != nil else { return }
        CMIODeviceStopStream(device, stream)
        pictures = nil
    }

    func show(_ image: CVPixelBuffer, picture: Bool) {
        guard let pictures, CMSimpleQueueGetCount(pictures) < CMSimpleQueueGetCapacity(pictures) else { return }     // the newest later, never a queue
        var f: CMFormatDescription?, b: CMSampleBuffer?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: image, formatDescriptionOut: &f)
        var t = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(CameraFormat.fps)), presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        guard let f, CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: image, formatDescription: f, sampleTiming: &t, sampleBufferOut: &b) == 0, let b else { return }
        let u = Unmanaged.passRetained(b)
        if CMSimpleQueueEnqueue(pictures, element: u.toOpaque()) != 0 { u.release() }
    }
}

/// TEST ONLY: a folder in place of the camera. Each picture's line: when, its size, and the number its top row's sixteen
/// blocks write, light for one and dark for none (Scripts/camera-check).
final class FolderSink: Sink {
    let dir: String
    private var on = false
    private var log: FileHandle?
    init(_ dir: String) {
        self.dir = dir
        FileManager.default.createFile(atPath: dir + "/shown.txt", contents: nil)
        log = FileHandle(forWritingAtPath: dir + "/shown.txt")
    }
    func apps() -> [String]? {
        let s = (try? String(contentsOfFile: dir + "/app", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "0"
        return s == "gone" ? nil : s == "0" || s.isEmpty ? [] : [s]
    }
    func start() -> Bool { on = true; return true }
    func stop() { on = false }
    func show(_ image: CVPixelBuffer, picture: Bool) {
        guard on else { return }
        CVPixelBufferLockBaseAddress(image, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        let w = CVPixelBufferGetWidth(image), h = CVPixelBufferGetHeight(image), r = CVPixelBufferGetBytesPerRowOfPlane(image, 0)
        let y = CVPixelBufferGetBaseAddressOfPlane(image, 0)!.assumingMemoryBound(to: UInt8.self)
        var n = 0
        for i in 0..<16 { n = n << 1 | (y[h / 16 * r + (2 * i + 1) * w / 32] > 125 ? 1 : 0) }
        log?.write(Data("\(Date().timeIntervalSince1970) \(picture ? "picture" : "still") \(w)x\(h) \(n)\n".utf8))
    }
}

// MARK: Decoding

final class Decoder {
    private var session: VTDecompressionSession?, format: CMFormatDescription?, sets: [Data] = []
    private var scaler: VTPixelTransferSession?

    /// The picture, at the camera's size; nil when it cannot be made.
    func decode(_ data: Data) -> CVPixelBuffer? {
        guard let p = CameraPicture.unpack(data) else { return nil }
        if !p.sets.isEmpty, p.sets != sets || session == nil { open(p.sets) }
        guard let session, let format else { return nil }
        var block: CMBlockBuffer?, sample: CMSampleBuffer?, size = p.unit.count
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: size, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: size, flags: 0, blockBufferOut: &block) == 0,
              let block, p.unit.withUnsafeBytes({ CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: size) }) == 0,
              CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1, sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample) == 0,
              let sample else { return nil }
        var image: CVPixelBuffer?
        let status = VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [], infoFlagsOut: nil) { s, _, made, _, _ in if s == 0 { image = made } }
        VTDecompressionSessionWaitForAsynchronousFrames(session)
        if status != 0 { close() }
        return image.flatMap(fitted)
    }

    private func open(_ s: [Data]) {
        close()
        let kept = s.map { $0 as NSData }
        var f: CMFormatDescription?
        CMVideoFormatDescriptionCreateFromHEVCParameterSets(allocator: nil, parameterSetCount: kept.count, parameterSetPointers: kept.map { $0.bytes.assumingMemoryBound(to: UInt8.self) },
                                                            parameterSetSizes: kept.map(\.length), nalUnitHeaderLength: 4, extensions: nil, formatDescriptionOut: &f)
        withExtendedLifetime(kept) {}
        guard let f else { return }
        VTDecompressionSessionCreate(allocator: nil, formatDescription: f, decoderSpecification: nil,
                                     imageBufferAttributes: [kCVPixelBufferPixelFormatTypeKey: CameraCard.pixelFormat, kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, decompressionSessionOut: &session)
        if let session { VTSessionSetProperty(session, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue) }
        format = f; sets = s
    }
    private func close() { if let session { VTDecompressionSessionInvalidate(session) }; session = nil; format = nil; sets = [] }

    /// A weak link's smaller picture, and one of another shape, inside the camera's own size.
    private func fitted(_ image: CVPixelBuffer) -> CVPixelBuffer? {
        guard CVPixelBufferGetWidth(image) != CameraFormat.width || CVPixelBufferGetHeight(image) != CameraFormat.height else { return image }
        if scaler == nil {
            VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &scaler)
            if let scaler { VTSessionSetProperty(scaler, key: kVTPixelTransferPropertyKey_ScalingMode, value: kVTScalingMode_Letterbox) }
        }
        guard let scaler, let to = CameraCard.buffer(width: CameraFormat.width, height: CameraFormat.height) else { return nil }
        return VTPixelTransferSessionTransferImage(scaler, from: image, to: to) == 0 ? to : nil
    }
}

// MARK: The program

signal(SIGPIPE, SIG_IGN)
let args = CommandLine.arguments
var look: () -> Void = {}
let sink: Sink
if args.count > 2, args[1] == "--test" { sink = FolderSink(args[2]) } else if let s = CameraSink(changed: { look() }) { sink = s } else { exit(3) }
let decoder = Decoder()
var watching: [String]?
var running = false
var card: String? = CameraPolicy.Card.starting.rawValue
var last: CVPixelBuffer?, lastAt = 0.0
var cards: [String: CVPixelBuffer] = [:]
func now() -> Double { ProcessInfo.processInfo.systemUptime }

look = {
    guard let apps = sink.apps() else { exit(3) }
    if apps != watching { watching = apps; say(["apps": apps]) }
    if apps.isEmpty, running { sink.stop(); running = false; last = nil }
    if !apps.isEmpty, !running { running = sink.start() }
}
/// The apps get something 15 times a second whatever comes: the last picture, or the card.
func still() {
    guard running, now() - lastAt > 0.06 else { return }
    var image = last
    if let card {
        if cards[card] == nil { cards[card] = CameraCard.draw(CameraPolicy.Card(rawValue: card)?.words ?? "", width: CameraFormat.width, height: CameraFormat.height) }
        image = cards[card]
    }
    if let image { sink.show(image, picture: false) }
}

let beat = DispatchSource.makeTimerSource(queue: queue)
var beats = 0
beat.schedule(deadline: .now(), repeating: args.count > 2 ? 0.1 : 2)
beat.setEventHandler { look(); beats += 1; if args.count <= 2 || beats % 10 == 1 { say(["alive": beats]) } }
beat.resume()
let steady = DispatchSource.makeTimerSource(queue: queue)
steady.schedule(deadline: .now(), repeating: 1.0 / 15, leeway: .milliseconds(5))
steady.setEventHandler { still(); idle() }
var steadyOn = true
/// No timer while nobody watches: the feeder then wakes for its beat alone.
func idle() { if !running, steadyOn { steadyOn = false; steady.suspend() } }
let wasLook = look
look = { wasLook(); if running, !steadyOn { steadyOn = true; steady.resume() } }
steady.resume()

func take(_ type: UInt8, _ d: Data) {
    if type == 3 {
        // The still stands until the first picture is there.
        if d.isEmpty, last == nil, let card { last = cards[card] }
        card = d.isEmpty ? nil : String(decoding: d, as: UTF8.self)
        if card != nil { last = nil }
        return
    }
    guard running else { return }
    guard let image = decoder.decode(d) else { say(["bad": 1]); return }
    guard card == nil else { return }
    last = image; lastAt = now()
    sink.show(image, picture: true)
}

func read(_ n: Int) -> Data {
    var d = Data()
    while d.count < n {
        guard let more = try? FileHandle.standardInput.read(upToCount: n - d.count), !more.isEmpty else {
            // Ship is gone or wants no camera: this ends too, even when CoreMediaIO hangs.
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) { exit(1) }
            queue.sync { sink.stop() }
            exit(0)
        }
        d.append(more)
    }
    return d
}
Thread.detachNewThread {
    while true {
        let h = read(5)
        let n = h.dropFirst().reduce(0) { $0 << 8 | Int($1) }
        guard n <= 4 << 20 else { exit(2) }
        let d = n > 0 ? read(n) : Data(), type = h[0]
        queue.async { take(type, d) }
    }
}
dispatchMain()
