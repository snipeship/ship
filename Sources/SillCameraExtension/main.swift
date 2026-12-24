// Ship Camera's extension (docs/iphone-mic-camera-plan.md §2): one camera, and a stream into it that only Ship's own feeder
// may use. Nothing is decided here: whatever the feeder brings goes out, and while nobody feeds it, a still. A change
// of this file asks every Mac to replace its extension, so what can live in the feeder does. Raise CURRENT_PROJECT_VERSION in
// Packaging/Camera/ShipCamera.xcodeproj with every change here.
import CoreMediaIO
import Foundation
import os

let log = Logger(subsystem: "local.snipeship.sill.camera", category: "extension")
let queue = DispatchQueue(label: "ship.camera", qos: .userInteractive)
let width = 1280, height = 720
/// The one program that may feed it.
let feederPath = "/Applications/Ship.app/Contents/Helpers/ShipCameraFeeder"

extension CMIOExtensionProperty {
    /// The processes that watch, by number, commas between: what the feeder reads (CoreMediaIO's selector 'SilD').
    static let demand = CMIOExtensionProperty(rawValue: "4cc_SilD_glob_0000")
}

final class Stream: NSObject, CMIOExtensionStreamSource {
    private(set) var stream: CMIOExtensionStream!
    private unowned let owner: Device
    private let sink: Bool
    let formats: [CMIOExtensionStreamFormat]

    init(_ name: String, _ id: String, sink: Bool, owner: Device) {
        self.owner = owner
        self.sink = sink
        var d: CMFormatDescription?
        CMVideoFormatDescriptionCreate(allocator: nil, codecType: CameraCard.pixelFormat, width: Int32(width), height: Int32(height), extensions: nil, formatDescriptionOut: &d)
        formats = [CMIOExtensionStreamFormat(formatDescription: d!, maxFrameDuration: CMTime(value: 1, timescale: 15), minFrameDuration: CMTime(value: 1, timescale: 30), validFrameDurations: nil)]
        super.init()
        stream = CMIOExtensionStream(localizedName: name, streamID: UUID(uuidString: id)!, direction: sink ? .sink : .source, clockType: .hostTime, source: self)
    }

    var availableProperties: Set<CMIOExtensionProperty> {
        sink ? [.streamActiveFormatIndex, .streamFrameDuration, .streamSinkBufferQueueSize, .streamSinkBuffersRequiredForStartup] : [.streamActiveFormatIndex, .streamFrameDuration]
    }
    func streamProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionStreamProperties {
        let p = CMIOExtensionStreamProperties(dictionary: [:])
        if properties.contains(.streamActiveFormatIndex) { p.activeFormatIndex = 0 }
        if properties.contains(.streamFrameDuration) { p.frameDuration = CMTime(value: 1, timescale: 30) }
        if sink, properties.contains(.streamSinkBufferQueueSize) { p.sinkBufferQueueSize = 2 }
        if sink, properties.contains(.streamSinkBuffersRequiredForStartup) { p.sinkBuffersRequiredForStartup = 1 }
        return p
    }
    func setStreamProperties(_ streamProperties: CMIOExtensionStreamProperties) throws {}

    func authorizedToStartStream(for client: CMIOExtensionClient) -> Bool {
        guard sink else { return true }
        var b = [UInt8](repeating: 0, count: 4096)
        let n = proc_pidpath(client.pid, &b, 4096)
        let path = n > 0 ? String(decoding: b.prefix(Int(n)), as: UTF8.self) : ""
        return queue.sync { owner.admits(client, path: path) }
    }
    func startStream() throws {
        queue.async { [self] in if sink { owner.feedStarted() } else { owner.watchersChanged() } }
        // The list of who watches may follow the call.
        if !sink { for after in [0.1, 1.0] { queue.asyncAfter(deadline: .now() + after) { [self] in owner.watchersChanged() } } }
    }
    func stopStream() throws { queue.async { [self] in if sink { owner.feedStopped() } else { owner.watchersChanged() } } }
}

/// Everything on `queue`.
final class Device: NSObject, CMIOExtensionDeviceSource {
    private(set) var device: CMIOExtensionDevice!
    private var source: Stream!, sink: Stream!
    private var feeder: CMIOExtensionClient?, feeding = false
    private var timer: DispatchSourceTimer?, lastFed = 0.0, looks = 0
    private var demand = ""
    private lazy var still = CameraCard.draw("Open Ship on your Mac", width: width, height: height)

    override init() {
        super.init()
        device = CMIOExtensionDevice(localizedName: "Ship Camera", deviceID: UUID(uuidString: "7C1E6B52-0E0B-4B0C-9F66-2D7A5E0C5A01")!, legacyDeviceID: nil, source: self)
        source = Stream("Ship Camera", "7C1E6B52-0E0B-4B0C-9F66-2D7A5E0C5A02", sink: false, owner: self)
        sink = Stream("Ship Camera Input", "7C1E6B52-0E0B-4B0C-9F66-2D7A5E0C5A03", sink: true, owner: self)
        do { try device.addStream(source.stream); try device.addStream(sink.stream) } catch { log.fault("streams: \(error.localizedDescription, privacy: .public)") }
    }

    var availableProperties: Set<CMIOExtensionProperty> { [.deviceTransportType, .deviceModel, .demand] }
    func deviceProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionDeviceProperties {
        let p = CMIOExtensionDeviceProperties(dictionary: [:])
        if properties.contains(.deviceTransportType) { p.transportType = 0x7669_7274 }       // 'virt'
        if properties.contains(.deviceModel) { p.model = "Ship Camera" }
        if properties.contains(.demand) {
            p.setPropertyState(CMIOExtensionPropertyState(value: queue.sync { demand } as NSString, attributes: .readOnlyPropertyAttribute), forProperty: .demand)
        }
        return p
    }
    func setDeviceProperties(_ deviceProperties: CMIOExtensionDeviceProperties) throws {}

    // MARK: Who watches

    func watchersChanged() {
        let now = source.stream.streamingClients.map { String($0.pid) }.sorted().joined(separator: ",")
        if now != demand {
            demand = now
            device.notifyPropertiesChanged([.demand: CMIOExtensionPropertyState<AnyObject>(value: now as NSString)])
            log.notice("watched by \(self.source.stream.streamingClients.count) apps")
        }
        if now.isEmpty { timer?.cancel(); timer = nil } else if timer == nil {
            // The feeder has half a second to come before anything is shown for it.
            lastFed = CMClockGetTime(CMClockGetHostTimeClock()).seconds
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now(), repeating: 0.1, leeway: .milliseconds(10))
            t.setEventHandler { [weak self] in self?.look() }
            t.resume()
            timer = t
        }
    }

    private func look() {
        looks += 1
        if looks % 10 == 0 { watchersChanged() }
        let now = CMClockGetTime(CMClockGetHostTimeClock())
        if now.seconds - lastFed > 0.5, let still { send(still, now) }
    }

    // MARK: The feeder

    func admits(_ client: CMIOExtensionClient, path: String) -> Bool {
        let free = !feeding || feeder?.clientID == client.clientID
        guard path == feederPath, free else {
            log.error("refused a feeder: \(path.isEmpty ? "no path" : path, privacy: .public)\(free ? "" : ", another feeds it", privacy: .public)")
            return false
        }
        feeder = client
        return true
    }
    func feedStarted() {
        guard let feeder, !feeding else { return }
        feeding = true
        consume(feeder)
    }
    func feedStopped() { feeding = false; feeder = nil }
    func gone(_ client: CMIOExtensionClient) {
        if feeder?.clientID == client.clientID { feedStopped() }
        watchersChanged()
    }

    private func consume(_ c: CMIOExtensionClient) {
        guard feeding, feeder?.clientID == c.clientID else { return }
        sink.stream.consumeSampleBuffer(from: c) { [weak self] buffer, sequence, _, _, _ in
            queue.async {
                guard let self, self.feeding else { return }
                guard let buffer, let image = CMSampleBufferGetImageBuffer(buffer) else {
                    queue.asyncAfter(deadline: .now() + .milliseconds(4)) { self.consume(c) }
                    return
                }
                let now = CMClockGetTime(CMClockGetHostTimeClock())
                self.sink.stream.notifyScheduledOutputChanged(CMIOExtensionScheduledOutput(sequenceNumber: sequence, hostTimeInNanoseconds: UInt64(now.seconds * 1e9)))
                self.lastFed = now.seconds
                self.send(image, now)
                self.consume(c)
            }
        }
    }

    /// A new description for every picture: a kept one is refused as soon as a picture's own tags differ (-12743).
    private func send(_ image: CVPixelBuffer, _ now: CMTime) {
        var d: CMFormatDescription?, b: CMSampleBuffer?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: image, formatDescriptionOut: &d)
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 30), presentationTimeStamp: now, decodeTimeStamp: .invalid)
        guard let d, CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: image, formatDescription: d, sampleTiming: &timing, sampleBufferOut: &b) == noErr, let b else { return }
        source.stream.send(b, discontinuity: [], hostTimeInNanoseconds: UInt64(now.seconds * 1e9))
    }
}

final class Provider: NSObject, CMIOExtensionProviderSource {
    private(set) var provider: CMIOExtensionProvider!
    private let device = Device()
    override init() {
        super.init()
        // Not `queue`: the properties and the feeder's check wait for it.
        provider = CMIOExtensionProvider(source: self, clientQueue: DispatchQueue(label: "ship.camera.clients"))
        do { try provider.addDevice(device.device); log.notice("started") } catch { log.fault("device: \(error.localizedDescription, privacy: .public)") }
    }
    func connect(to client: CMIOExtensionClient) throws {}
    func disconnect(from client: CMIOExtensionClient) { queue.async { self.device.gone(client) } }
    var availableProperties: Set<CMIOExtensionProperty> { [.providerManufacturer] }
    func providerProperties(forProperties properties: Set<CMIOExtensionProperty>) throws -> CMIOExtensionProviderProperties {
        let p = CMIOExtensionProviderProperties(dictionary: [:])
        if properties.contains(.providerManufacturer) { p.manufacturer = "Ship" }
        return p
    }
    func setProviderProperties(_ providerProperties: CMIOExtensionProviderProperties) throws {}
}

let provider = Provider()
CMIOExtensionProvider.startService(provider: provider.provider)
CFRunLoopRun()
