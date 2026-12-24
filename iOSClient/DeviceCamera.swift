import AVFoundation
import Combine
import Network
import StreamProtocol
import SwiftUI
import UIKit

// MARK: - This device's camera as Ship Camera on the Mac (docs/iphone-mic-camera-plan.md)

/// Share Camera: the app's one switch, off until the person turns it on, then kept; iOS's permission, asked only then.
final class CameraSwitch: ObservableObject {
    static let shared = CameraSwitch()
    static let changed = Notification.Name("SillCameraSwitchChanged")
    static let storedKey = "Sill.shareCamera"

    @Published private(set) var on = false { didSet { if on != oldValue { UserDefaults.standard.set(on, forKey: Self.storedKey) } } }
    @Published private(set) var permission = CameraSwitch.read()
    @Published private(set) var asking = false
    /// The person just turned it on: the next offer takes the camera from another device.
    private(set) var claimOwed = false

    private init() { on = UserDefaults.standard.bool(forKey: Self.storedKey) && permission == .granted }

    static func read() -> CameraPolicy.Permission {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return .granted
        case .notDetermined: return .undetermined
        default: return .denied
        }
    }

    func set(_ wanted: Bool) {
        guard wanted else { put(false); return }
        permission = Self.read()
        guard permission == .undetermined else { put(permission == .granted); return }
        asking = true
        AVCaptureDevice.requestAccess(for: .video) { yes in
            DispatchQueue.main.async { [self] in
                asking = false
                permission = yes ? .granted : .denied
                put(yes)
            }
        }
    }

    private func put(_ v: Bool) {
        on = v; claimOwed = v
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }
    func claimSpent() { claimOwed = false }

    /// Back in front: Settings may have changed it.
    func reread() {
        #if DEBUG
        if Self.standIn { return }
        #endif
        let p = Self.read()
        guard p != permission else { return }
        permission = p
        if p == .denied { put(false) }
    }

    #if DEBUG
    private(set) static var standIn = false
    /// The harness's photos: nothing asked.
    func debugSet(on: Bool, permission: CameraPolicy.Permission) { Self.standIn = true; self.permission = permission; self.on = on; claimOwed = false }
    #endif
}

/// One session's camera: the rule (CameraPolicy.Device) stepped at each change, the offers it makes, the capture and the
/// lane it runs. Main thread, but for the pictures, which go from the camera to the lane on the lane's own queue.
final class DeviceCamera: ObservableObject {
    private unowned let client: StreamClient
    /// What the views show.
    @Published private(set) var rule = CameraPolicy.Device()
    @Published private(set) var otherWindow = false
    @Published private(set) var link = CameraLink.State.starting
    @Published private(set) var filming = false
    @Published private(set) var back = false

    private let queue = DispatchQueue(label: "sill.camera.lane", qos: .userInteractive)
    private(set) lazy var capture: CameraCapture = make()
    private var lane: CameraLink?
    private var offered: CameraOffer?
    private var clock: Timer?
    private var road: Int32?, roadTurn = 0, roadAt = 0.0
    private var unwantedSince: Double?
    private var bag: Set<AnyCancellable> = []

    init(client: StreamClient) {
        self.client = client
        let c = NotificationCenter.default
        c.publisher(for: CameraSwitch.changed).sink { [weak self] _ in self?.update() }.store(in: &bag)
        c.publisher(for: UIApplication.didBecomeActiveNotification).sink { [weak self] _ in
            CameraSwitch.shared.reread()
            // iOS may have taken the socket while Ship was away.
            self?.takeRoad()
            self?.update()
        }.store(in: &bag)
    }

    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    /// An app on the Mac watches this device's camera, on or off: the button is there.
    var held: Bool { (rule.switchOn && rule.chosen && rule.holds(at: Self.now)) || Self.debugShown }
    var off: Bool { rule.hidden }
    var app: String? { rule.word?.app }

    var row: CameraPolicy.Row {
        CameraPolicy.row(rule, mac: client.macName.isEmpty ? "the Mac" : client.macName, device: StreamClient.deviceWord, otherWindow: otherWindow, now: Self.now)
    }
    /// The Mac could take it: what the hub chooses by.
    var taken: Bool { rule.connected && !rule.locked && rule.word.map { [CameraWord.idle, CameraWord.another, CameraWord.wanted].contains($0.state) } == true }

    /// What is wrong, for the panel: only what stands for longer than a moment.
    var trouble: String? {
        if rule.unavailable { return CameraPolicy.Copy.noCamera(device: StreamClient.deviceWord) }
        if rule.busy { return CameraPolicy.Copy.busy }
        if rule.hot { return CameraPolicy.Copy.hot(device: StreamClient.deviceWord) }
        guard !off else { return nil }
        return link == .blocked ? CameraPolicy.Copy.blocked : link == .weak ? CameraPolicy.Copy.weak : nil
    }

    // MARK: The person's

    func turn(off: Bool) { client.noteAction(); rule.hidden = off; update() }
    func flip() {
        client.noteAction()
        back.toggle()
        rule.unavailable = false
        if filming { capture.start(back: back) }
        update()
    }

    // MARK: What happens

    /// Kind 46 from the Mac.
    func heard(_ word: CameraWord) {
        rule.word = word
        rule.wordAt = Self.now
        update()
    }
    func chosen(_ on: Bool, otherWindow other: Bool) {
        if otherWindow != other { otherWindow = other }
        rule.chosen = on
        update()
    }
    /// A new connection carries the session: the Mac's word and this device's offer begin anew on it. The camera films on,
    /// for as long as the last word stands.
    func moved() { offered = nil; update() }
    func began() { offered = nil; rule.word = nil; update() }

    func update() {
        var r = rule
        r.switchOn = CameraSwitch.shared.on
        r.permission = CameraSwitch.shared.permission
        r.connected = client.connected
        if !r.connected { r.word = nil; offered = nil }
        r.locked = client.lockWhy != nil
        r.foreground = client.sceneInFront
        let now = Self.now, holds = r.holds(at: now)
        // Camera Off is for this call: over once no app has watched for a while, with the Mac there and unlocked to say so.
        if holds || !r.connected || r.locked { unwantedSince = nil } else if unwantedSince == nil { unwantedSince = now }
        if let u = unwantedSince, now - u > 5 { r.hidden = false; r.busy = false; r.hot = false; if !holds { back = false } }
        if r != rule { rule = r }

        if let o = r.offer {
            let claim = o.on && CameraSwitch.shared.claimOwed
            if o != offered || claim {
                offered = o
                if claim { CameraSwitch.shared.claimSpent() }
                client.send(.camera, payload: Wire.encode(CameraOffer(on: o.on, claim: claim ? true : nil, pause: o.pause)))
            }
        }

        let films = r.films(at: now)
        // The lane stands as long as the Mac's word for it, through a pause: its key is good for one run of numbers.
        let address = r.switchOn && r.chosen && !r.locked && holds ? r.word?.lane : nil
        if address != lane?.address { open(address) }
        if films != filming {
            filming = films
            films ? capture.start(back: back) : capture.stop()
            #if DEBUG
            print("camera: \(films ? "on" : "off")")
            #endif
        }
        if holds || unwantedSince != nil && (r.hidden || back) {
            if clock == nil { clock = .scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() } }
        } else { clock?.invalidate(); clock = nil }
    }

    private func tick() {
        // A way that carries nothing is tried anew: the network may have changed under it.
        if lane != nil, filming, link == .weak || link == .blocked, Self.now - roadAt > 6 { takeRoad() }
        update()
    }

    private func make() -> CameraCapture {
        let c = CameraCapture(pictures: queue)
        c.onPicture = { [weak self] image, at in self?.onLane?.offer(image, at: at) }
        c.onTrouble = { [weak self] t in
            guard let self else { return }
            rule.busy = t == .busy; rule.hot = t == .hot; rule.unavailable = t == .missing
            update()
        }
        return c
    }

    // MARK: The lane

    /// On `queue`: where the pictures go.
    private var onLane: CameraLink?

    private func open(_ address: CameraLane.Address?) {
        let old = lane
        lane = nil
        link = .starting
        closeRoad()
        let new = address.map { CameraLink(address: $0, queue: queue) }
        queue.async { [weak self] in
            old?.stop()
            self?.onLane = new
            new?.onState = { s in DispatchQueue.main.async { [weak self] in if let self, self.lane === new { self.link = s } } }
        }
        lane = new
        takeRoad()
    }

    /// The way to the Mac's port: straight to where the session's own connection goes, or through Ship's Tailscale when that
    /// is what carries it.
    private func takeRoad() {
        guard let lane else { return }
        closeRoad()
        roadAt = Self.now
        let turn = roadTurn, port = lane.address.port
        guard let node = client.session?.nodeHost else {
            guard let host = client.sessionAddress else { return }
            queue.async { lane.start(host: host, port: port) }
            return
        }
        guard let socket = CameraLink.open("127.0.0.1"), let from = CameraLink.loopbackPort(socket) else { return }
        road = TailnetLibrary.shared.lane(host: node, port: port, from: from, on: .main) { [weak self] relay in
            guard let self, self.roadTurn == turn, self.lane === lane, let relay else { close(socket); return }
            self.queue.async { lane.start(host: "127.0.0.1", port: Int(relay), socket: socket) }
        }
    }

    private func closeRoad() {
        roadTurn += 1
        if let road { TailnetLibrary.shared.cancel(road) }
        road = nil
    }

    #if DEBUG
    /// The harness's photos (`-SillCameraCase`): no camera, no lane.
    static var debugShown = false
    func debugSet(_ r: CameraPolicy.Device, link: CameraLink.State = .flowing) { rule = r; self.link = link }
    #else
    static let debugShown = false
    #endif
}
