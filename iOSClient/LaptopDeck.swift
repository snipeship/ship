import AudioToolbox
import SwiftUI
import UIKit
import StreamProtocol

// The laptop deck: in the laptop pose the lower half of the iPhone Duo is a MacBook's, a keyboard and a trackpad, under
// the window bar (docs/iphone-duo-plan.md, the laptop pose). Where everything is: LaptopDeckLayout. What the keys send:
// LaptopDeckKeys. What it is made of: LaptopDeckPaint. Here are the view, the one UIKit view that takes every touch on
// the keys, and the switch between the keyboard and the large trackpad.
//
// The deck owns its paint and its keys and nothing of the session: the trackpad is the stream screen's own
// (`TrackpadView`, clear, so the inset shows), and so are the latched modifiers (`latched`, `locked`), which a click on
// the trackpad or the picture spends as it does with the key row.

/// What the stream screen's trackpad needs to know of the deck it is in.
struct LaptopDeckPad {
    /// `TrackpadView.verticalSpan`: a stroke down moves the pointer as far as the same stroke across.
    let verticalSpan: CGFloat
}

enum LaptopDeckSettings {
    /// The large trackpad rather than the keyboard, as it was left.
    static let largeTrackpadKey = "Sill.laptopDeckLargeTrackpad"
    /// What the key's feel was before the looks (KeyFeel.stored): a switch, on unless turned off.
    static let hapticsKey = "Sill.laptopDeckHaptics"
}

/// This device's microphone while the Mac hears it: whether it is muted, and the button's tap.
struct LaptopDeckMicrophone {
    let muted: Bool
    let toggle: () -> Void
}

/// This device's camera while an app on the Mac watches it: the button that shows it.
struct LaptopDeckCamera {
    let client: StreamClient
    let camera: DeviceCamera
}

struct LaptopDeck<Pad: View>: View {
    /// The room under the window bar, down to the foot of the screen.
    let size: CGSize
    /// How far the metal reaches up behind what is above the deck (the window bar), so the whole lower half is one piece.
    var plateAbove: CGFloat = 0
    @Binding var latched: KeyModifiers
    @Binding var locked: KeyModifiers
    /// False while something covers the deck (Settings, the tour): every key comes up, and touches do nothing.
    var active = true
    /// To the Mac: `StreamClient.sendFromKeyRow`.
    let send: (InputEvent) -> Void
    /// Calls the system keyboard (`InputOverlayProxy.toggleKeyboard`).
    let showSystemKeyboard: () -> Void
    /// The stream screen's: what is clicked on the picture and the trackpad goes through it (`LaptopDeckModel.carry`).
    let model: LaptopDeckModel
    /// Nil while nothing on the Mac uses this device's microphone.
    var microphone: LaptopDeckMicrophone? = nil
    /// Nil while nothing there watches its camera.
    var camera: LaptopDeckCamera? = nil
    @ViewBuilder let trackpad: (LaptopDeckPad) -> Pad

    @AppStorage(LaptopDeckSettings.largeTrackpadKey) private var largeTrackpad = false
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let look = Look.shared, tones = look.deck
        let layout = LaptopDeckLayout(size: size, mode: largeTrackpad ? .largeTrackpad : .keyboard, scale: displayScale)
        ZStack(alignment: .topLeading) {
            LaptopDeckPlate()
                .frame(width: size.width, height: size.height + plateAbove)
                .offset(y: -plateAbove)

            DeckInset(radius: LaptopDeckLayout.wellRadius, fill: Color(hex: tones.well))
                .deckPlaced(layout.well)
                .allowsHitTesting(false)

            // The keys under the trackpad in the order VoiceOver reads them, and beside each other for touches: neither
            // is ever over the other.
            LaptopDeckKeyboard(layout: layout, model: model, latched: $latched, locked: $locked, active: active,
                               dress: LaptopDeckDress(tones: tones, backlight: look.backlight, accent: look.tones.accent), feel: look.feel, clicks: look.clicks,
                               send: send, showSystemKeyboard: showSystemKeyboard, showKeyboard: { setLarge(false) })
                .deckPlaced(layout.keyArea)
                // Two keyboards, not one that changes: the old one's keys all come up as it goes.
                .id(layout.mode)
                .transition(.opacity)

            ZStack {
                DeckInset(radius: layout.trackpadRadius,
                          fill: LinearGradient(colors: [Color(hex: tones.padTop), Color(hex: tones.padLow)], startPoint: .top, endPoint: .bottom),
                          shade: 0.35, lip: 0.16)
                    .allowsHitTesting(false)
                trackpad(LaptopDeckPad(verticalSpan: layout.trackpadSpan))
                    .clipShape(RoundedRectangle(cornerRadius: layout.trackpadRadius, style: .continuous))
                    .accessibilityLabel("Trackpad")
            }
            .deckPlaced(layout.trackpad)

            if let rect = layout.systemKeyboardButton {
                restButton("globe", "System keyboard", hint: "For other languages, emoji and dictation", action: showSystemKeyboard)
                    .deckPlaced(rect)
                    .transition(.opacity)
            }
            if let rect = layout.microphoneButton, let microphone {
                restButton(microphone.muted ? "mic.slash.fill" : "mic.fill", MicrophonePolicy.Copy.mute(muted: microphone.muted),
                           hint: MicrophonePolicy.Copy.muteHint, tint: microphone.muted ? Palette.barLabel : .orange, action: microphone.toggle)
                    .deckPlaced(rect)
                    .transition(.opacity)
            }
            if let rect = layout.cameraButton, let c = camera {
                CameraButton(client: c.client, camera: c.camera, laptop: true) {
                    restLabel(c.camera.filming ? "video.fill" : "video.slash.fill", tint: c.camera.filming ? .orange : Palette.barLabel)
                }
                .buttonStyle(RestButtonStyle())
                .deckPlaced(rect)
                .transition(.opacity)
            }
            if let rect = layout.trackpadSizeButton {
                restButton("arrow.up.left.and.arrow.down.right", "Large trackpad", hint: "Puts the keyboard away", action: { setLarge(true) })
                    .deckPlaced(rect)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .disabled(!active)
    }

    private func setLarge(_ large: Bool) {
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.28)) { largeTrackpad = large }
    }

    /// The quiet buttons in the palm rests.
    private func restButton(_ symbol: String, _ label: String, hint: String, tint: Color = Palette.barLabel, action: @escaping () -> Void) -> some View {
        Button(action: action) { restLabel(symbol, tint: tint) }
        .buttonStyle(RestButtonStyle())
        .accessibilityLabel(label)
        .accessibilityHint(hint)
    }
}

private func restLabel(_ symbol: String, tint: Color) -> some View {
    Image(systemName: symbol)
        .font(.system(size: 17, weight: .medium))
        .foregroundStyle(tint)
        .frame(width: LaptopDeckLayout.buttonSize, height: LaptopDeckLayout.buttonSize)
        .contentShape(Rectangle())
}

private struct RestButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Circle().fill(.white.opacity(configuration.isPressed ? 0.2 : 0.08)))
            .overlay(Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.32), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

private extension View {
    func deckPlaced(_ rect: CGRect) -> some View {
        frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
    }
}

/// The keys' state, one for the stream screen's life, with nothing held in it while no deck shows.
final class LaptopDeckModel: ObservableObject {
    var keys = LaptopDeckKeys()
    /// The keyboard on screen, whose keys these are.
    weak var surface: LaptopDeckSurface?

    /// What an event of the picture's or the trackpad's goes to the Mac as, with a modifier held on the deck
    /// (LaptopDeckKeys.carry). Called from touches and gestures, never inside a SwiftUI update.
    func carry(_ event: InputEvent) -> [InputEvent] {
        let out = keys.carry(event)
        if out.count > 1 { surface?.changed() }      // a modifier went down for it: its timer has nothing left to do
        return out
    }
}

// MARK: - The keys

/// How the caps are dressed: their finish, and the light under them.
struct LaptopDeckDress: Equatable {
    let tones: DeckTones
    let backlight: Backlight
    let accent: UInt32
    func glow(across: CGFloat) -> UIColor? { backlight.light(accent: accent, across: Double(across), on: tones.capTop.1).map { UIColor(hex: $0) } }
}

/// The system keyboard's own clicks, which the silent switch silences.
enum DeckClick {
    static func play(_ key: DeckKey) {
        let sound: SystemSoundID = key.id == "delete" ? 1155 : key.isModifier || key.role == .capsLock ? 1156 : 1104
        AudioServicesPlaySystemSound(sound)
    }
}

struct LaptopDeckKeyboard: UIViewRepresentable {
    let layout: LaptopDeckLayout
    let model: LaptopDeckModel
    @Binding var latched: KeyModifiers
    @Binding var locked: KeyModifiers
    let active: Bool
    let dress: LaptopDeckDress
    let feel: KeyFeel
    let clicks: Bool
    let send: (InputEvent) -> Void
    let showSystemKeyboard: () -> Void
    let showKeyboard: () -> Void

    func makeUIView(context: Context) -> LaptopDeckSurface {
        let view = LaptopDeckSurface(model: model)
        update(view)
        return view
    }

    func updateUIView(_ view: LaptopDeckSurface, context: Context) { update(view) }

    private func update(_ view: LaptopDeckSurface) {
        view.send = send
        view.onLatch = { latched = $0; locked = $1 }
        view.onButton = { $0 == .systemKeyboard ? showSystemKeyboard() : showKeyboard() }
        view.feel = feel
        view.clicks = clicks
        view.dress = dress
        view.show(layout)
        view.adopt(latched: latched, locked: locked)
        view.active = active
    }

    static func dismantleUIView(_ view: LaptopDeckSurface, coordinator: ()) { view.leave() }
}

/// The keyboard: one view, one layer per cap, every touch taken here. A SwiftUI button per key would press late, one
/// finger at a time, and leave dead gaps between the caps.
final class LaptopDeckSurface: UIView {
    var send: (InputEvent) -> Void = { _ in }
    var onLatch: (KeyModifiers, KeyModifiers) -> Void = { _, _ in }
    var onButton: (DeckKey.Role) -> Void = { _ in }
    var feel = KeyFeel.light { didSet { if feel != oldValue { tick = Self.tick(feel); tick?.prepare() } } }
    var clicks = false
    /// The caps' colours and the light under them.
    var dress = LaptopDeckDress(tones: Look.shared.deck, backlight: .off, accent: 0) { didSet { if dress != oldValue { repaint() } } }
    var active = true { didSet { if !active, oldValue { letGo() } } }

    private let model: LaptopDeckModel
    private var layout: LaptopDeckLayout?
    private var caps: [String: CapLayer] = [:]
    /// Which cap each finger pressed, for as long as it holds it.
    private var touches: [UITouch: LaptopDeckLayout.Cap] = [:]
    private var pictures: [Picture: CGImage] = [:]
    private var modifierWords: CGFloat = 9.5
    private var holdTimer: Timer?
    private var tick = LaptopDeckSurface.tick(.light)
    private static func tick(_ feel: KeyFeel) -> UIImpactFeedbackGenerator? {
        switch feel {
        case .off: return nil
        case .light: return UIImpactFeedbackGenerator(style: .light)
        case .firm: return UIImpactFeedbackGenerator(style: .rigid)
        }
    }
    /// The latch as SwiftUI last handed it over (`adopt`).
    private var handed: (KeyModifiers, KeyModifiers) = ([], [])

    private struct Picture: Hashable {
        let id: String
        let width: CGFloat
        let height: CGFloat
        let state: DeckPaint.CapState
    }

    private final class CapLayer: CALayer {
        var state = DeckPaint.CapState()
        var rest = CGRect.zero
    }

    init(model: LaptopDeckModel) {
        self.model = model
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
        isOpaque = false
        for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(letGo), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(repaint), name: UIAccessibility.darkerSystemColorsStatusDidChangeNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("never in a nib") }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        guard newWindow != nil else { leave(); return }
        if model.surface !== self { model.surface?.letGo() }
        model.surface = self
        tick?.prepare()
    }

    /// Gone from the screen. While the keyboard fades into the other mode's, that one has the keys already and what is
    /// down is its own.
    func leave() {
        guard model.surface === self || model.surface == nil else { return }
        letGo()
    }

    // MARK: What shows

    func show(_ next: LaptopDeckLayout) {
        guard next != layout else { return }
        if layout != nil { letGo() }       // the keys moved under the fingers
        layout = next
        pictures = [:]
        if let narrow = next.caps.first(where: { $0.key.role == .control }) { modifierWords = DeckPaint.modifierWords(narrowest: narrow.rect.width) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var gone = caps
        for cap in next.caps {
            let layer = gone.removeValue(forKey: cap.key.id) ?? CapLayer()
            layer.transform = CATransform3DIdentity
            layer.rest = cap.rect.insetBy(dx: -DeckPaint.bleed, dy: -DeckPaint.bleed)
            layer.frame = layer.rest
            if layer.superlayer == nil { self.layer.addSublayer(layer) }
            caps[cap.key.id] = layer
        }
        for (id, layer) in gone { layer.removeFromSuperlayer(); caps[id] = nil }
        CATransaction.commit()
        paint(force: true)
        accessibilityElements = next.caps.map { DeckKeyElement(surface: self, cap: $0) }
        #if DEBUG
        LaptopDeckRehearsal.run(on: self, layout: next)
        #endif
    }

    @objc private func repaint() { pictures = [:]; paint(force: true) }

    /// Every cap whose look changed takes its new picture, at once: going down is never animated; coming up settles.
    private func paint(force: Bool = false) {
        guard let layout else { return }
        var pressed = Set(touches.values.map(\.key.id))
        #if DEBUG
        pressed.formUnion(LaptopDeckRehearsal.pressed)
        #endif
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for cap in layout.caps {
            guard let layer = caps[cap.key.id] else { continue }
            let state = look(cap.key, pressed: pressed.contains(cap.key.id))
            guard force || state != layer.state else { continue }
            let was = layer.state.pressed
            layer.state = state
            layer.contentsScale = layout.scale
            layer.contents = picture(cap, state)
            if state.pressed != was { sink(layer, state.pressed) }
        }
        CATransaction.commit()
    }

    private func sink(_ layer: CapLayer, _ down: Bool) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        layer.removeAnimation(forKey: "sink")
        let sunk = CATransform3DScale(CATransform3DMakeTranslation(0, 1, 0), 0.965, 0.955, 1)
        layer.transform = down ? sunk : CATransform3DIdentity
        guard !down else { return }
        let rise = CABasicAnimation(keyPath: "transform")
        rise.fromValue = sunk
        rise.toValue = CATransform3DIdentity
        rise.duration = 0.11
        rise.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(rise, forKey: "sink")
    }

    private func look(_ key: DeckKey, pressed: Bool) -> DeckPaint.CapState {
        let keys = model.keys
        var state = DeckPaint.CapState(pressed: pressed, fn: keys.fnActive, contrast: UIAccessibility.isDarkerSystemColorsEnabled)
        if case .pair = key.legend { state.shift = keys.active.contains(.shift) }
        if let flag = LaptopDeckKeys.flag(key) {
            state.lit = keys.active.contains(flag)
            state.locked = keys.locked.contains(flag)
        } else if key.role == .fn {
            state.lit = keys.fnActive
            state.locked = keys.fnLocked
        } else if key.role == .capsLock {
            state.lamp = keys.capsLock
        }
        return state
    }

    private func picture(_ cap: LaptopDeckLayout.Cap, _ state: DeckPaint.CapState) -> CGImage? {
        let id = Picture(id: cap.key.id, width: cap.rect.width, height: cap.rect.height, state: state)
        if let made = pictures[id] { return made }
        let light = layout.map { 1 - cap.rect.midY / max(1, $0.well.height) } ?? 0.5
        let made = DeckPaint.cap(cap.key, size: cap.rect.size, state: state, light: light, modifierWords: modifierWords, scale: layout?.scale ?? 3,
                                 tones: dress.tones, glow: dress.glow(across: cap.rect.midX / max(1, layout?.well.width ?? 1))).cgImage
        pictures[id] = made
        return made
    }

    // MARK: Touches

    override func touchesBegan(_ began: Set<UITouch>, with event: UIEvent?) {
        guard active, let layout else { return }
        for touch in began.sorted(by: { $0.timestamp < $1.timestamp }) {
            guard let cap = layout.key(at: touch.location(in: self)) else { continue }
            touches[touch] = cap
            forward(model.keys.down(cap.key, finger: ObjectIdentifier(touch), at: touch.timestamp))
            tick?.impactOccurred(intensity: feel == .firm ? 1 : 0.7)
            tick?.prepare()
            if clicks { DeckClick.play(cap.key) }
        }
        changed()
    }

    override func touchesMoved(_ moved: Set<UITouch>, with event: UIEvent?) {
        guard let layout else { return }
        var any = false
        for touch in moved {
            guard let cap = touches[touch], !layout.holds(cap, at: touch.location(in: self)) else { continue }
            touches[touch] = nil
            forward(model.keys.slidOff(ObjectIdentifier(touch), at: touch.timestamp))
            any = true
        }
        if any { changed() }
    }

    override func touchesEnded(_ ended: Set<UITouch>, with event: UIEvent?) {
        var button: DeckKey.Role?
        for touch in ended.sorted(by: { $0.timestamp < $1.timestamp }) {
            if let cap = touches.removeValue(forKey: touch), cap.key.isButton { button = cap.key.role }
            forward(model.keys.up(ObjectIdentifier(touch), at: touch.timestamp))
        }
        changed()
        if let button { onButton(button) }
    }

    override func touchesCancelled(_ cancelled: Set<UITouch>, with event: UIEvent?) {
        for touch in cancelled {
            touches[touch] = nil
            forward(model.keys.up(ObjectIdentifier(touch), at: touch.timestamp, cancelled: true))
        }
        changed()
    }

    private func forward(_ events: [InputEvent]) { events.forEach(send) }

    /// After anything a finger did: the caps, the stream screen's latch, and the timer of a modifier just touched.
    fileprivate func changed() {
        paint()
        onLatchIfChanged()
        holdTimer?.invalidate()
        holdTimer = nil
        guard let due = model.keys.nextHold else { return }
        let timer = Timer(timeInterval: max(0.001, due - ProcessInfo.processInfo.systemUptime), repeats: false) { [weak self] _ in
            guard let self else { return }
            self.forward(self.model.keys.elapsed(at: max(due, ProcessInfo.processInfo.systemUptime)))
            self.changed()
        }
        RunLoop.main.add(timer, forMode: .common)      // also while something on the screen scrolls
        holdTimer = timer
    }

    private var told: (KeyModifiers, KeyModifiers) = ([], [])

    private func onLatchIfChanged() {
        let now = (model.keys.latched, model.keys.locked)
        guard now != told else { return }
        told = now
        onLatch(now.0, now.1)
    }

    /// The latch as the stream screen has it. Only a change made there counts: a click spent it. What comes back of the
    /// deck's own words may be a moment old, and is not one.
    func adopt(latched: KeyModifiers, locked: KeyModifiers) {
        guard (latched, locked) != handed else { return }
        handed = (latched, locked)
        guard (latched, locked) != (model.keys.latched, model.keys.locked) else { return }
        model.keys.adopt(latched: latched, locked: locked)
        told = (latched, locked)
        paint()
    }

    /// Every key up on the Mac and nothing latched. Called wherever a finger's release might never be heard.
    @objc func letGo() {
        holdTimer?.invalidate()
        holdTimer = nil
        touches = [:]
        forward(model.keys.releaseAll())
        paint()
        guard (model.keys.latched, model.keys.locked) != told else { return }
        told = ([], [])
        // This may be inside a SwiftUI update (the deck going away), where a binding must not be written.
        DispatchQueue.main.async { [onLatch] in onLatch([], []) }
    }

    // MARK: VoiceOver, Switch Control, Voice Control

    @discardableResult func activate(_ cap: LaptopDeckLayout.Cap) -> Bool {
        guard active else { return false }
        if cap.key.isButton { onButton(cap.key.role); return true }
        forward(model.keys.press(cap.key, at: ProcessInfo.processInfo.systemUptime))
        changed()
        return true
    }

    fileprivate func spoken(_ key: DeckKey) -> (name: String, value: String?) {
        let keys = model.keys
        if key.role == .capsLock { return (key.name, keys.capsLock ? "On" : "Off") }
        if key.role == .fn { return (key.name, keys.fnLocked ? "Locked" : keys.fnActive ? "On for the next key" : nil) }
        if let flag = LaptopDeckKeys.flag(key) {
            return (key.name, keys.locked.contains(flag) ? "Locked" : keys.active.contains(flag) ? "On for the next key" : nil)
        }
        return (keys.fnActive ? key.fnName ?? key.name : key.name, nil)
    }
}

/// One key for the assistive technologies, read as a keyboard's.
private final class DeckKeyElement: UIAccessibilityElement {
    private weak var surface: LaptopDeckSurface?
    private let cap: LaptopDeckLayout.Cap

    init(surface: LaptopDeckSurface, cap: LaptopDeckLayout.Cap) {
        self.surface = surface
        self.cap = cap
        super.init(accessibilityContainer: surface)
        accessibilityFrameInContainerSpace = cap.cell
        accessibilityTraits = cap.key.isButton ? .button : .keyboardKey
        accessibilityIdentifier = "deck.\(cap.key.id)"
    }

    override var accessibilityLabel: String? {
        get { surface?.spoken(cap.key).name }
        set {}
    }
    override var accessibilityValue: String? {
        get { surface?.spoken(cap.key).value }
        set {}
    }
    override func accessibilityActivate() -> Bool { surface?.activate(cap) ?? false }
}
