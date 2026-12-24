import SwiftUI
import UIKit
import StreamProtocol

/// Settings over the stream: the Mac and the connection to it, the picture and sound it sends, how touch and keys work,
/// this device's place on the tailnet, and what is this device's own.
///
/// Where it goes is SettingsPane's: one side of the iPhone Duo's fold while it is half folded, with the picture in view on
/// the other, and the whole stream screen everywhere else. It is in the view hierarchy, not a sheet or a full-screen
/// cover: a presentation knows nothing of the half-folded crease, and the layout harness draws a fake Duo screen which one
/// would escape.
///
/// One column of sections (`SettingsPane.Section`), each a solid group of rows; glass is only on Done and on the jumps to
/// the sections (`JumpList` beside the rows, `JumpBar` under them). What is changed often is in the sections; what is set
/// once or never is behind a row that opens a page of its own (`Page`), most of it behind Advanced. A row says what it
/// does in its title, and where that is not enough in one line under it. Words under a group only say what a person would
/// otherwise be surprised by.
///
/// The Mac's settings show `client.settings.displayed` (the Mac's value with this device's unanswered pick over it) and
/// send through `client.changeSettings`, one field per control, from its action only. The rest are this device's own
/// preferences, each read where it acts and never sent. Errors show inline, never in alerts.
struct HostSettingsPanel: View {
    @ObservedObject var client: StreamClient
    /// Share Microphone, the app's one switch (MicrophoneSwitch; docs/microphone-plan.md).
    @ObservedObject private var microphoneSwitch = MicrophoneSwitch.shared
    @ObservedObject private var cameraSwitch = CameraSwitch.shared
    /// Done, Esc or ⌘., and the VoiceOver escape gesture.
    let close: () -> Void
    /// Pair This iPhone…: the stream screen puts the panel away and covers the stream with the pairing overlay.
    var pairThisDevice: () -> Void = {}
    /// Take the Tour: the stream screen puts the panel away and shows the tour of its layout.
    var takeTour: () -> Void = {}
    /// What's New: the same, with What's New's one card (TourPolicy.whatsNewRun).
    var whatsNew: () -> Void = {}
    /// Full Screen (docs/full-screen-plan.md): the stream screen puts the panel away and hides its controls; nil where
    /// the panel shows no such row.
    var fullScreen: FullScreenRow? = nil
    /// The safe area at the screen's bottom edge, the home indicator's, which the stream screen ignores: the
    /// pane's content keeps clear of it. The window's (StreamScreen's `deviceInsets`; in the harness its fake
    /// screen's), since a reader that ignores an edge reports no inset there, this pane's own included.
    var bottomInset: CGFloat = 0

    /// Full Screen's row: whether a hide can start now (FullScreenPolicy.hideAllowed, the panel itself not
    /// counted), whether Ship's window covers the screen (the row's line says why it is dimmed when it does not),
    /// and the hide.
    struct FullScreenRow {
        let offered: Bool
        let coversScreen: Bool
        let hide: () -> Void
    }

    /// The pages a row opens, over the sections, each with its way back.
    enum Page: String {
        case look, gestures, files, recording, advanced, privacy, licenses

        var title: String {
            switch self {
            case .look: return LookCopy.title
            case .gestures: return "Three-finger gestures"
            case .files: return "Files and clipboard"
            case .recording: return "Recording"
            case .advanced: return "Advanced"
            case .privacy: return "Support and privacy"
            case .licenses: return "Licenses"
            }
        }

        /// Whose row opens it: that section's jump is lit while the page is up.
        var section: SettingsPane.Section {
            switch self {
            case .gestures: return .controls
            case .look, .files, .recording, .advanced: return .device
            case .privacy, .licenses: return .about
            }
        }
    }

    @AccessibilityFocusState private var titleFocused: Bool
    /// The page over the sections; nil: the sections.
    @State private var page: Page? = HostSettingsPanel.startPage
    /// The sections whose title has reached the top of the rows, and whether the rows are at their end: which jump is lit
    /// (`SettingsPane.Section.current`).
    @State private var passed: Set<SettingsPane.Section> = []
    @State private var atEnd = false
    /// The jump just taken stays lit until a finger scrolls the rows: a short section near the end never reaches the top.
    @State private var jumped: SettingsPane.Section? = nil
    /// A jump to take: the scroll view goes there and clears it.
    @State private var jump: SettingsPane.Section? = nil
    /// Two seconds on this connection and still no state: the Mac runs a Ship without settings.
    @State private var olderMac = false
    /// Bumped when Low Power Mode toggles, so the frame rate's words are read again.
    @State private var powerState = 0
    /// Leaving the tailnet ends the connection it carries, so it asks first.
    @State private var leaving: Leave? = nil
    private enum Leave { case signOut, useApp }

    @ObservedObject private var tailnet = TailnetNode.shared
    /// Opening Ship goes straight to the last Mac (LaunchConnect): on unless turned off.
    @AppStorage(LaunchConnect.key) private var connectAtLaunch = true

    @AppStorage(StreamClient.gesturesKey) private var gesturesOn = true
    @AppStorage(StreamClient.reverseScrollKey) private var reverseScroll = false
    @AppStorage(ModifierLock.switchKey) private var holdToLock = ModifierLock.defaultOn
    @AppStorage(MacKeyCommands.key) private var macKeyCommands = MacKeyCommands.defaultOn
    @AppStorage(PinchRouting.zoomOnMacKey) private var pinchZoomsMac = PinchRouting.zoomOnMacDefault
    @AppStorage(PinchRouting.rotateKey) private var rotateOnMac = PinchRouting.rotateDefault
    @AppStorage(StreamClient.pictureInPictureKey) private var pictureInPicture = PictureInPicturePolicy.defaultOn
    /// Read by the stream screen as the panel closes (its `largerPictureHeld`).
    @AppStorage(StreamClient.largerPictureKey) private var largerPicture = false
    @AppStorage(PhoneKeyRow.arrowKeysKey) private var arrowKeys = PhoneKeyRow.arrowKeysDefault
    @AppStorage(FullScreenPolicy.shakeKey) private var shakeShowsControls = true
    @AppStorage(StreamClient.recordSoundKey) private var recordSound = true
    /// Whether Larger Picture is offered here, the stream screen's say (`largerPictureOffered`): only on an
    /// iPhone without a hinge whose picture it makes larger.
    @Environment(\.largerPictureOffered) private var offersLargerPicture
    @AppStorage(TouchHold.key) private var holdThenDrag = TouchHold.defaultOn
    @AppStorage(StreamClient.clipboardKey) private var clipboardOn = true
    @AppStorage(TouchMode.defaultsKey) private var touchModeRaw = TouchMode.direct.rawValue
    /// Hold, then drag and Follow the pointer act in Direct Touch alone: dimmed in Trackpad mode (TouchMode).
    private var directTouchRowsAct: Bool { TouchMode.directTouchRowsAct(TouchMode.stored(touchModeRaw)) }
    @AppStorage(PencilSettings.pressureKey) private var pencilOn = false
    @AppStorage(PencilSettings.ignoreFingersKey) private var pencilIgnoresFingers = true
    @AppStorage(PencilSettings.smoothingKey) private var pencilSmooths = false
    @AppStorage(PencilSettings.brushOutlineKey) private var pencilOutline = false
    /// Read for its changes; the length through `ThumbnailHold.seconds(stored:)`, which takes
    /// `-Sill.thumbnailHold 0.3`'s string too.
    @AppStorage(ThumbnailHold.key) private var storedThumbnailHold = ThumbnailHold.standard
    private var thumbnailHold: Double {
        _ = storedThumbnailHold
        return ThumbnailHold.seconds(stored: UserDefaults.standard.object(forKey: ThumbnailHold.key))
    }
    @AppStorage(PhoneKeyboardLift.switchKey) private var hideThumbnailsWhileTyping = PhoneKeyboardLift.defaultOn
    @AppStorage(StreamZoom.FollowPointer.key) private var followPointer = StreamZoom.FollowPointer.defaultOn
    @AppStorage(StreamClient.pasteRightAwayKey) private var pasteRightAway = true
    @AppStorage(StreamClient.clipboardImagesKey) private var clipboardImages = false
    @AppStorage(StreamClient.askBeforeReceivingKey) private var askBeforeReceiving = true
    @AppStorage(StreamClient.photosAutoSaveKey) private var photosAutoSave = false
    /// Photos' add-only access was refused as the switch went on: the words under it say where to allow it.
    @State private var photosDenied = false
    @State private var filesPickerShown = false
    @State private var photosPickerShown = false
    /// VoiceOver is on: it keeps three-finger swipes and taps for itself, so the gestures' page says its rows do them.
    @State private var voiceOver = HostSettingsPanel.voiceOverRunning
    /// The Duo's fold across the stream screen, in its space, which the pane shares (StreamScreen, iOS 27.1).
    @Environment(\.duoFold) private var duoFold
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var lit

    private var mac: String { client.macName.isEmpty ? "the Mac" : client.macName }
    /// The same at the start of a sentence, or as a title.
    private var macFirst: String { client.macName.isEmpty ? "The Mac" : client.macName }
    /// "iPhone" or "iPad", by the idiom the layouts read (`DuoLayout.phoneArrangement`: the device's own, or
    /// DEBUG `-SillIdiom phone|pad`, so one simulator photographs the panel as either says it).
    private var device: String { DuoLayout.phoneArrangement ? "iPhone" : "iPad" }
    private var sections: [SettingsPane.Section] { SettingsPane.Section.shown(tailscale: TailnetNode.isAvailable) }
    private var currentSection: SettingsPane.Section {
        page?.section ?? jumped ?? SettingsPane.Section.current(passed: passed, atEnd: atEnd, of: sections)
    }

    // MARK: The harness

    /// DEBUG `-SillSettingsEnd 1`: the rows start scrolled to their end, so a photo shows the last section.
    private static var startsAtEnd: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "SillSettingsEnd")
        #else
        return false
        #endif
    }

    /// DEBUG `-SillSettingsScroll <word>`: a section's own name (`mac`, `picture`, `sound`, `controls`, `tailscale`,
    /// `device`, `about`) starts the rows there, a page's (`look`, `gestures`, `files`, `recording`, `advanced`,
    /// `privacy`, `licenses`) opens it, and each older word opens what holds its row now, scrolled to the row where the
    /// page is long.
    private static var start: (page: Page?, section: SettingsPane.Section?, row: String?) {
        #if DEBUG
        guard let word = UserDefaults.standard.string(forKey: "SillSettingsScroll") else { return (nil, nil, nil) }
        if let page = Page(rawValue: word) { return (page, nil, nil) }
        if let section = SettingsPane.Section(rawValue: word) { return (nil, section, nil) }
        switch word {
        case "mute", "mic": return (nil, .sound, nil)
        case "pip", "fullscreen": return (nil, .picture, nil)
        case "reverse", "follow", "touch", "holddrag", "pinch", "keys": return (nil, .controls, nil)
        case "clipboard", "clipboardgroup": return (.files, nil, nil)
        case "appicon": return (.look, nil, LookControls.iconsID)
        case "vdesk": return (.advanced, nil, nil)
        case "hold", "typing": return (.advanced, nil, advancedTouchID)
        case "commands", "lock": return (.advanced, nil, advancedKeysID)
        case "pencil": return (.advanced, nil, advancedPencilID)
        default: return (nil, nil, nil)
        }
        #else
        return (nil, nil, nil)
        #endif
    }
    private static var startPage: Page? { start.page }
    private static let topID = "top"
    private static let advancedTouchID = "advancedTouch"
    private static let advancedKeysID = "advancedKeys"
    private static let advancedPencilID = "advancedPencil"

    /// `UIAccessibility.isVoiceOverRunning`; DEBUG `-SillVoiceOver 1` says it is, for the harness's
    /// photos of what VoiceOver changes.
    static var voiceOverRunning: Bool {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "SillVoiceOver") { return true }
        #endif
        return UIAccessibility.isVoiceOverRunning
    }
    /// A Mac running the iPad app, where Advanced has Send ⌘ shortcuts (MacKeyCommands.offered) and there is no
    /// Touch mode (TouchMode.offered); DEBUG `-SillSettingsMac 1` says it is, for a photo.
    private static var onAMac: Bool {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "SillSettingsMac") { return true }
        #endif
        return ProcessInfo.processInfo.isiOSAppOnMac
    }

    /// The rows grow with Dynamic Type to the third accessibility size, each stacking its value under its words when they
    /// need the width. The title and the jumps stop earlier, so on a phone on its side they never take the rows' room.
    private static let largestRowType = DynamicTypeSize.accessibility3
    private static let largestPinnedType = DynamicTypeSize.xxLarge

    // MARK: The pane

    var body: some View {
        GeometryReader { geo in
            // The safe area beside the stream screen, by the sensor housing of an iPhone on its side or the Duo's
            // cover's camera: the pane's ground and its scroll view reach through it.
            let layout = SettingsPane.Layout(size: geo.size, bottomInset: bottomInset,
                                             leadingInset: geo.safeAreaInsets.leading, trailingInset: geo.safeAreaInsets.trailing,
                                             fold: duoFold, rightToLeft: layoutDirection == .rightToLeft)
            ZStack(alignment: .topLeading) {
                ground(layout)
                arranged(layout)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            #if DEBUG
            // The console's line for the photo gates: how the pane sits on this screen, at each change.
            .onChange(of: layout.description, initial: true) { _, line in print("settings: " + line) }
            #endif
        }
        .tint(Palette.accent)
        // VoiceOver stays inside while it is open, the escape gesture goes back, then closes it, and focus starts
        // on its title.
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { back() }
        // Esc on a hardware keyboard, with priority over the text and focus systems, as the tour's and the pairing
        // overlay's do: SwiftUI's `.cancelAction` shortcut on Done (kept for ⌘.) does not ask for priority
        // (docs/hardware-keyboard-plan.md §1).
        .background(EscapeKey(action: back))
        .fileImporter(isPresented: $filesPickerShown, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { client.sendFiles(FilePickers.sources(files: urls)) }
        }
        .sheet(isPresented: $photosPickerShown) {
            PhotosPickerSheet { results in
                photosPickerShown = false
                FilePickers.send(results, client: client)
            }
            .ignoresSafeArea()
        }
        .onAppear { titleFocused = true }
        // A refused change: the control has already gone back to the Mac's value, and the reason is under it.
        .sensoryFeedback(.warning, trigger: client.settingsRefusals)
        .onChange(of: client.settingsRefusals) { _, _ in
            AccessibilityNotification.Announcement("\(macFirst) kept its setting").post()
        }
        .onChange(of: client.settingsProblem) { _, problem in
            if let problem { AccessibilityNotification.Announcement(problem).post() }
        }
        .task(id: client.connectedAt) {
            olderMac = false
            let elapsed = client.connectedAt.map { Date().timeIntervalSince($0) } ?? 0
            if elapsed < 2 { try? await Task.sleep(for: .seconds(2 - elapsed)) }
            if !Task.isCancelled { olderMac = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)) { _ in
            powerState += 1
        }
        .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.voiceOverStatusDidChangeNotification).receive(on: RunLoop.main)) { _ in
            voiceOver = Self.voiceOverRunning
        }
    }

    /// Deep water, darker toward the bottom, over exactly what the pane covers: it takes every touch there, and none on
    /// the picture's side of the fold.
    @ViewBuilder private func ground(_ l: SettingsPane.Layout) -> some View {
        let water = LinearGradient(colors: [Palette.groundTop, Palette.groundLow], startPoint: .top, endPoint: .bottom)
        Group {
            if l.place == .whole {
                water.ignoresSafeArea()
            } else {
                water.frame(width: l.pane.width, height: l.pane.height).paneAt(x: l.pane.minX, y: l.pane.minY)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {}
        .accessibilityHidden(true)
    }

    private func arranged(_ l: SettingsPane.Layout) -> some View {
        ZStack(alignment: .topLeading) {
            // The sections stay where they are, scrolled as they were, while a page is over them.
            sectionsScroll(l)
                .opacity(page == nil ? 1 : 0)
                .allowsHitTesting(page == nil)
                .accessibilityHidden(page != nil)
            if let page {
                pageScroll(page, l)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(x: layoutDirection == .rightToLeft ? -28 : 28)))
            }
            if let list = l.list {
                sidebar(l).frame(width: list.width, height: list.height, alignment: .top).paneAt(x: list.minX, y: list.minY)
            } else {
                titleLine(l).frame(width: l.column.width).paneAt(x: l.column.minX, y: l.page.minY + Self.top)
                bar(l)
            }
            // Done, one round glass button, in the pane's top trailing corner on every screen.
            ShipRoundButton(symbol: "checkmark", label: "Done", size: SettingsPane.done, action: close)
                .keyboardShortcut(.cancelAction)
                .paneAt(x: l.doneX, y: l.page.minY + Self.top)
                .accessibilitySortPriority(-1)
        }
    }

    /// From the pane's top to its title and Done: clear of the Duo's inner display's rounded corners, where the stream
    /// screen hides the status bar.
    private static let top: CGFloat = 14
    /// The title's line, from the pane's top to where rows scroll out under it.
    private static let titleLine = top + SettingsPane.done + 6
    private static let barHeight: CGFloat = 60

    // MARK: Title and jumps

    /// With the bar: the title over the rows, and a page's own with its way back.
    private func titleLine(_ l: SettingsPane.Layout) -> some View {
        Group {
            if let page { pageTitle(page) } else {
                Text("Settings")
                    .font(.title.weight(.bold))
                    .tracking(-0.4)
                    .foregroundStyle(Palette.text)
                    .padding(.leading, 4)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($titleFocused)
            }
        }
        .frame(maxWidth: .infinity, minHeight: SettingsPane.done, maxHeight: SettingsPane.done, alignment: .leading)
        .padding(.trailing, SettingsPane.done + 8)
        .dynamicTypeSize(...Self.largestPinnedType)
    }

    private func pageTitle(_ page: Page) -> some View {
        HStack(spacing: 12) {
            ShipRoundButton(symbol: "chevron.backward", label: "Back", size: SettingsPane.done) { show(nil) }
            Text(page.title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity, minHeight: SettingsPane.done, maxHeight: SettingsPane.done, alignment: .leading)
    }

    /// With room beside the rows: the title, and the sections under it.
    private func sidebar(_ l: SettingsPane.Layout) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Settings")
                .font(.title2.weight(.bold))
                .tracking(-0.3)
                .foregroundStyle(Palette.text)
                .padding(.leading, 14)
                .frame(height: SettingsPane.done)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleFocused)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(sections) { section in
                        let on = section == currentSection
                        Button { go(to: section) } label: {
                            HStack(spacing: 10) {
                                Image(systemName: symbol(section)).font(.system(size: 16, weight: .medium)).frame(width: 24)
                                Text(section.jump(device: device)).font(.body.weight(on ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(on ? Palette.text : Palette.barLabel)
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background { if on { litPill } }
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.top, Self.top)
        .padding(.bottom, l.foot)
        .dynamicTypeSize(...Self.largestPinnedType)
    }

    private var litPill: some View {
        Capsule().fill(Palette.controlOpen).matchedGeometryEffect(id: "lit", in: lit)
    }

    /// With no room beside them: the sections in one glass bar over the foot of the rows, each a symbol over its word, as
    /// the stream's own bar has them.
    private func bar(_ l: SettingsPane.Layout) -> some View {
        HStack(spacing: 0) {
            ForEach(sections) { section in
                let on = section == currentSection
                Button { go(to: section) } label: {
                    VStack(spacing: 3) {
                        Image(systemName: symbol(section)).font(.system(size: 18, weight: .medium)).frame(height: 22)
                        Text(section.jump(device: device)).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(on ? Palette.text : Palette.barLabel)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { if on { litPill } }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(section.title(device: device))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .frame(width: l.column.width, height: Self.barHeight)
        .shipPlate(Capsule(), overPicture: true)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sections")
        .paneAt(x: l.column.minX, y: l.page.maxY - l.foot - Self.barHeight)
    }

    private func symbol(_ section: SettingsPane.Section) -> String {
        switch section {
        case .mac: return macSymbol
        case .picture: return "display"
        case .sound: return "speaker.wave.2"
        case .controls: return "hand.point.up.left"
        case .tailscale: return "circle.grid.3x3.fill"
        case .device: return device == "iPad" ? "ipad" : "iphone"
        case .about: return "info.circle"
        }
    }

    /// The Mac as its name says it is; a laptop when it does not.
    private var macSymbol: String {
        let name = client.macName.lowercased()
        if name.contains("mini") { return "macmini" }
        if name.contains("studio") { return "macstudio" }
        if name.contains("imac") { return "desktopcomputer" }
        if name.contains("mac pro") { return "macpro.gen3" }
        return "laptopcomputer"
    }

    /// A page over the sections, or back to them.
    private func show(_ next: Page?) {
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.28)) { page = next }
        AccessibilityNotification.ScreenChanged().post()
    }

    /// Esc, and VoiceOver's escape gesture: out of a page first, then out of Settings.
    private func back() { if page == nil { close() } else { show(nil) } }

    private func go(to section: SettingsPane.Section) {
        if page != nil { show(nil) }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { jumped = section }
        jump = section
    }

    // MARK: The rows' scroll views

    private func sectionsScroll(_ l: SettingsPane.Layout) -> some View {
        ScrollViewReader { reader in
            scroll(l, top: l.list == nil ? Self.titleLine : 0) {
                VStack(alignment: .leading, spacing: 0) {
                    recordingTopRow
                    callouts
                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: 0) { rows(section) }
                            .padding(.top, section == .mac ? 0 : 26)
                            .id(section)
                            // Whether its title is at the top third of the rows: it changes only as the title crosses the
                            // line, so scrolling redraws nothing else.
                            .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).minY <= 90 } action: { above in
                                withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
                                    if above { passed.insert(section) } else { passed.remove(section) }
                                }
                            }
                    }
                }
                .padding(.top, l.list == nil ? 8 : Self.top)
                .id(Self.topID)
            }
            .modifier(StartAnchor(atEnd: Self.startsAtEnd))
            .onScrollGeometryChange(for: Bool.self) { g in
                g.contentOffset.y > 40 && g.contentOffset.y + g.containerSize.height >= g.contentSize.height - 30
            } action: { _, end in
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { atEnd = end }
            }
            .onScrollPhaseChange { _, phase in if phase == .interacting { jumped = nil } }
            .onChange(of: jump) { _, to in
                guard let to else { return }
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.4)) {
                    // The first jump goes to the very top, where a callout or the recording's row may be over the Mac.
                    if to == .mac { reader.scrollTo(Self.topID, anchor: .top) } else { reader.scrollTo(to, anchor: .top) }
                }
                jump = nil
            }
            #if DEBUG
            // `-SillSettingsScroll`: the jump itself, once the rows have their heights.
            .task {
                guard let section = Self.start.section else { return }
                try? await Task.sleep(for: .seconds(0.6))
                go(to: section)
            }
            #endif
        }
    }

    private func pageScroll(_ page: Page, _ l: SettingsPane.Layout) -> some View {
        ScrollViewReader { reader in
            scroll(l, top: Self.titleLine) {
                VStack(alignment: .leading, spacing: 0) { rows(page) }.padding(.top, 8)
            }
            #if DEBUG
            // `-SillSettingsScroll`: the jump itself, once the rows have their heights.
            .task {
                guard let row = Self.start.row else { return }
                try? await Task.sleep(for: .seconds(0.6))
                reader.scrollTo(row, anchor: .top)
            }
            #endif
        }
        .overlay(alignment: .topLeading) {
            if l.list != nil {
                pageTitle(page).frame(width: l.column.width).dynamicTypeSize(...Self.largestPinnedType)
                    .paneAt(x: l.column.minX, y: l.page.minY + Self.top)
            }
        }
    }

    /// A scroll view over the whole pane, under the list, its rows in the column, so a drag anywhere on the pane scrolls them.
    /// `top`: what is pinned over its top. Rows end above the bar, or the home indicator, and scroll on under them.
    private func scroll<Content: View>(_ l: SettingsPane.Layout, top: CGFloat, @ViewBuilder _ content: () -> Content) -> some View {
        let area = l.pane
        return ScrollView {
            content()
                .frame(width: l.column.width, alignment: .leading)
                .padding(.leading, l.column.minX - area.minX)
                .padding(.bottom, l.foot + (l.list == nil ? Self.barHeight + 16 : 8))
                .frame(width: area.width, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .modifier(SystemEdgeEffect())
        .dynamicTypeSize(...Self.largestRowType)
        .frame(width: area.width, height: max(0, area.height - top))
        .mask { EdgeFade(foot: l.list == nil ? l.foot + Self.barHeight : 0) }
        .modifier(ScrollAreaOutline())
        // Its span is the pane's: nothing of the safe area beside the screen is left inside it.
        .ignoresSafeArea(edges: .horizontal)
        .paneAt(x: area.minX, y: area.minY + top)
    }

    // MARK: - The sections

    @ViewBuilder private func rows(_ section: SettingsPane.Section) -> some View {
        switch section {
        case .mac: macRows
        case .picture: pictureRows
        case .sound: soundRows
        case .controls: controlsRows
        case .tailscale: tailscaleRows
        case .device: deviceRows
        case .about: aboutRows
        }
    }

    /// Something to know before touching anything: the encoder is down, the Mac did not answer, or the link cannot carry
    /// the quality (the Mac's own judgement, docs/remote-bundle-plan.md §6.7, with a button that picks what it
    /// recommends; from an older Mac, which judges nothing, the round-trip test).
    @ViewBuilder private var callouts: some View {
        if let state = client.settings.host {
            if state.softwareEncoder {
                Callout(text: "\(macFirst)’s video encoder is busy, so for now the picture is Standard at up to 60 fps.")
            }
            if let problem = client.settingsProblem { Callout(text: problem) }
            if let callout = AwayCopy.callout(link: state.link, away: state.away, mac: mac) {
                Callout(text: callout.text, button: callout.button.map { b in
                    Callout.Action(title: b.title, spoken: b.spoken) { client.changeSettings(b.change) }
                })
            } else if AwayCopy.showsRttCallout(away: state.away, remote: client.remoteRoute != nil, slowLink: client.slowLink) {
                Callout(text: "The picture is arriving slowly. Choose Low quality or Standard resolution.")
            }
        }
    }

    // MARK: This Mac

    @ViewBuilder private var macRows: some View {
        Rows {
            HStack(spacing: 14) {
                Image(systemName: macSymbol)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Palette.text)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Palette.controlOpen))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(client.macName.isEmpty ? "Mac" : client.macName)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    // What actually runs, which confirms a change took effect; or why nothing of the Mac shows.
                    Text(standing)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 12)
            .rowFrame()
            .accessibilityElement(children: .combine)
            ValueRow(title: "Connection", value: connection)
            ValueRow(title: "Response", value: AwayCopy.response(ms: client.linkStats?.rtt?.median))
            if offersPairing {
                ActionRow(title: "Pair this \(device)…", action: pairThisDevice)
            }
            ActionRow(title: "Disconnect", ink: Palette.danger) { client.disconnect() }
                .accessibilityLabel("Disconnect from \(mac)")
        }
        if offersPairing { Footer("\(macFirst) shows a code to scan. Pair once and Ship can always find it.") }
    }

    /// "2880 × 1800 at 60 fps", "Not streaming", or a locked Mac's reason (docs/locked-mac-plan.md; the off-console view
    /// has its own words).
    private var standing: String {
        if let why = client.lockWhy {
            return client.lockView ? LockedMac.viewPanelLine : LockedMac.line(mac: client.macName, why: why)
        }
        guard client.settings.host != nil else { return "Connected" }
        guard let s = client.settings.host?.stream else { return "Connected, nothing is streaming" }
        return "\(s.width) × \(s.height) at \(s.fps)\u{00A0}fps" + (s.onVirtualDisplay ? ", on its virtual display" : "")
    }

    /// How this session reaches the Mac: the tailnet's own path when Ship's node carries it, else what the session knows.
    private var connection: String {
        if client.remoteRoute != nil, tailnet.state.isConnected, let path = TailnetCopy.path(tailnet.path) { return path }
        if let route = client.remoteRoute {
            let phrase = route.phrase
            return phrase.prefix(1).uppercased() + phrase.dropFirst()
        }
        return client.route?.word ?? "Connected"
    }

    /// Pair This iPhone… shows only in a session that is not paired and can be (DiscoveryPolicy.awayFromHome).
    private var offersPairing: Bool {
        guard let info = client.macInfo else { return false }
        if case .pairThisDevice = DiscoveryPolicy.awayFromHome(saved: client.macInfoSaved, remoteSession: client.remoteRoute != nil,
                                                               remoteAccess: info.remoteAccess, tlsAtHome: client.sessionAtHomeOverTLS) {
            return true
        }
        return false
    }

    // MARK: Picture

    @ViewBuilder private var pictureRows: some View {
        SectionTitle("Picture")
        if let state = client.settings.host, let shown = client.settings.displayed {
            Rows {
                AdaptiveRow(title: "Quality", since: client.settings.pendingSince(.bitrate),
                            selection: binding(shown.bitrate) { HostSettingsChange(bitrate: $0) },
                            choices: qualities(shown.bitrate), value: AwayCopy.quality(shown.bitrate))
                AdaptiveRow(title: "Resolution", since: client.settings.pendingSince(.captureScale),
                            selection: binding(shown.captureScale) { HostSettingsChange(captureScale: $0) },
                            choices: [(2.0, "Retina"), (1.0, "Standard")], value: shown.captureScale >= 1.5 ? "Retina" : "Standard")
                AdaptiveRow(title: "Frame rate", since: client.settings.pendingSince(.maxFPS),
                            selection: binding(shown.maxFPS) { HostSettingsChange(maxFPS: $0) },
                            choices: [(60, "Up to 60 fps"), (120, "Up to 120 fps")], value: "Up to \(shown.maxFPS)\u{00A0}fps")
            }
            Footer(pictureFooter(state, shown))
        } else {
            Rows {
                if olderMac {
                    Text("Update Ship on \(mac) to change the picture from here.")
                        .foregroundStyle(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 12)
                        .rowFrame()
                } else {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small).tint(Palette.muted)
                        Text("Asking \(mac) for its settings…").foregroundStyle(Palette.muted)
                    }
                    .rowFrame()
                }
            }
        }
        Rows {
            if let fullScreen {
                ActionRow(title: "Full screen", detail: fullScreen.coversScreen ? "Swipe in from the left edge to bring the controls back"
                                                                                : "Works while Ship fills the screen",
                          symbol: "arrow.up.left.and.arrow.down.right", action: fullScreen.hide)
                    .disabled(!fullScreen.offered)
                    .accessibilityHint(FullScreenPolicy.Copy.rowHint)
            }
            if PictureInPicture.supported {
                ToggleRow(title: PictureInPicturePolicy.Copy.title, detail: PictureInPicturePolicy.Copy.detail(mac: mac), isOn: $pictureInPicture)
                    .onChange(of: pictureInPicture) { _, on in
                        client.noteAction()
                        PictureInPictureHub.shared.update()
                        #if DEBUG
                        print("pip: the switch \(on ? "on" : "off")")
                        #endif
                    }
            }
        }
        .padding(.top, 14)
    }

    private func qualities(_ now: Int) -> [(Int, String)] {
        var all = QualityPreset.allCases.map { ($0.rawValue, AwayCopy.quality($0.rawValue)) }
        // Set by hand on the Mac: shown while it is the value, as the Mac's own menu does.
        if QualityPreset(rawValue: now) == nil { all.append((now, AwayCopy.quality(now))) }
        return all
    }

    /// What a person could not guess of these three: whose they are, the other quality where the Mac keeps two, and a
    /// frame rate this device will not ask for.
    private func pictureFooter(_ state: HostSettingsState, _ shown: StreamSettings) -> String {
        _ = powerState
        var lines: [String] = []
        let remote = client.awayCapsFrameRate
        let wanted = StreamClient.wantedFPS(remote: remote)
        if shown.maxFPS > wanted {
            if ProcessInfo.processInfo.isLowPowerModeEnabled, StreamClient.screenMaximumFPS() >= 120, StreamClient.wantedFPS() < 120 {
                lines.append("Low Power Mode holds this \(device) to \(wanted)\u{00A0}fps.")
            } else {
                lines.append("This \(device) shows up to \(wanted)\u{00A0}fps" + (remote && StreamClient.wantedFPS() > wanted ? " on this connection." : "."))
            }
        }
        lines.append(AwayCopy.footnote(state.away, mac: mac) ?? "All your devices share these choices.")
        if !state.persistent { lines.append("\(macFirst) forgets them when it stops streaming.") }
        return lines.joined(separator: " ")
    }

    /// Shows the value the panel displays; moving the control sends that one field. Nothing else
    /// ever sends (not `onChange(of:)`, not a state arriving).
    private func binding<V>(_ value: V, _ change: @escaping (V) -> HostSettingsChange) -> Binding<V> {
        Binding(get: { value }, set: { client.changeSettings(change($0)) })
    }

    // MARK: Sound

    /// Send Audio is the Mac's, for every device (docs/audio-plan.md, Q8 as Noah revised it on 2026-10-27); Mute is this
    /// device's own, and there for every Mac with sound, so a device can keep itself silent before any turns it on.
    @ViewBuilder private var soundRows: some View {
        let send = client.settings.displayed?.sendAudio
        SectionTitle("Sound")
        Rows {
            ToggleRow(title: "Send audio", since: client.settings.pendingSince(.sendAudio),
                      isOn: binding(send ?? false) { HostSettingsChange(sendAudio: $0) })
                .disabled(send == nil)
            if client.macHasSound {
                ToggleRow(title: "Mute on this \(device)", isOn: Binding(get: { client.soundMuted }, set: { client.setSoundMuted($0) }))
                    .accessibilityInputLabels(["Mute", "Mute on this \(device)"])
            }
        }
        if send == true, let note = client.settings.host?.audioNote {
            Footer(note, warning: true)
        } else if send == nil, client.settings.host != nil {
            Footer("Update Ship on \(mac) to hear it here.")
        } else if send == true {
            Footer("\(macFirst) keeps playing its sound too.")
        }
        microphoneRows
        cameraRows
    }

    /// The camera's, in the same form (CameraPolicy.row).
    @ViewBuilder private var cameraRows: some View {
        if case .shown(let enabled, let footnote) = client.camera.row {
            Rows {
                ToggleRow(title: CameraPolicy.Copy.rowTitle,
                          isOn: Binding(get: { cameraSwitch.on || cameraSwitch.asking }, set: { on in client.noteAction(); cameraSwitch.set(on) }))
                    .disabled(!enabled)
                    .accessibilityHint(CameraPolicy.Copy.rowSpoken(mac: mac, device: device))
                if cameraSwitch.permission == .denied {
                    NavRow(title: MicrophonePolicy.Copy.openSettings) {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
            }
            .padding(.top, 10)
            Footer(footnote)
        }
    }

    /// This device's microphone as Ship Microphone on the Mac (docs/iphone-mic-camera-plan.md), shown as
    /// MicrophonePolicy.row says: none for a Mac that cannot take it or a locked one, off and dimmed with the reason while
    /// it cannot. Turning it on asks iOS's permission the first time; refused, it goes back off and says so.
    @ViewBuilder private var microphoneRows: some View {
        if case .shown(let enabled, let footnote) = client.microphoneRow {
            Rows {
                ToggleRow(title: MicrophonePolicy.Copy.rowTitle,
                          isOn: Binding(get: { microphoneSwitch.on || microphoneSwitch.asking },
                                        set: { on in client.noteAction(); microphoneSwitch.set(on) }))
                    .disabled(!enabled)
                    .accessibilityHint(MicrophonePolicy.Copy.rowSpoken(mac: mac, device: device))
                if microphoneSwitch.permission == .denied {
                    NavRow(title: MicrophonePolicy.Copy.openSettings) {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
            }
            .padding(.top, 10)
            Footer(footnote)
        }
    }

    // MARK: Controls

    @ViewBuilder private var controlsRows: some View {
        SectionTitle("Controls")
        Rows {
            if TouchMode.offered(isiOSAppOnMac: Self.onAMac) {
                // What the stream screens do with what is stored (TouchMode.stored: anything but "trackpad" is Direct
                // Touch), so a stray value never leaves the row without one.
                let mode = TouchMode.stored(touchModeRaw)
                AdaptiveRow(title: "Touch mode", since: nil, selection: Binding(get: { mode }, set: { touchModeRaw = $0.rawValue }),
                            choices: TouchMode.allCases.map { ($0, $0.title) }, value: mode.title)
            }
            let zoomsMac = PinchRouting.shownZoomOnMac(stored: pinchZoomsMac, macTakesPinch: macTakesPinch)
            AdaptiveRow(title: "Pinch", since: nil, selection: Binding(get: { zoomsMac }, set: { pinchZoomsMac = $0 }),
                        choices: [(false, "Zooms the picture"), (true, "Zooms on \(mac)")],
                        value: zoomsMac ? "Zooms on \(mac.count <= PinchRouting.segmentNameLimit ? mac : "the Mac")" : "Zooms the picture")
                .disabled(!PinchRouting.enabled(macTakesPinch: macTakesPinch))
            NavRow(title: Page.gestures.title, value: gesturesOn ? "On" : "Off") { show(.gestures) }
            ToggleRow(title: "Hold, then drag", isOn: $holdThenDrag).disabled(!directTouchRowsAct)
            ToggleRow(title: "Follow the pointer", isOn: $followPointer).disabled(!directTouchRowsAct)
            ToggleRow(title: "Reverse scrolling", isOn: $reverseScroll)
            if PhoneKeyRow.offered(phoneArrangement: DuoLayout.phoneArrangement) {
                ToggleRow(title: "Arrow keys in the key row", isOn: $arrowKeys)
            }
        }
        if !directTouchRowsAct {
            Footer("The whole picture is \(mac)’s trackpad now: drag to move the pointer, tap to click.")
        }
    }

    private var macTakesPinch: Bool { PinchRouting.macTakes(client.hostPinch) }
    private var macTakesGestures: Bool { (client.hostGestures ?? 0) >= TrackpadGesture.generation }

    // MARK: Tailscale

    /// Ship's own place on the tailnet (TailnetNode), only in a build that has it.
    @ViewBuilder private var tailscaleRows: some View {
        SectionTitle("Tailscale")
        Rows {
            switch tailnet.state {
            case .connected(let name, _):
                ValueRow(title: "Status", value: "Connected", dot: Palette.good)
                ValueRow(title: "Name on your tailnet", value: name)
                if let path = TailnetCopy.path(tailnet.path) { ValueRow(title: "Path to \(mac)", value: path) }
                useAppRow
                ActionRow(title: TailnetCopy.signOut, ink: Palette.danger) { leaving = .signOut }
            case .off:
                ActionRow(title: TailnetCopy.connect) { tailnet.connect() }
            case .starting:
                ValueRow(title: "Status", value: "Connecting…")
                useAppRow
            case .needsSignIn:
                ActionRow(title: TailnetCopy.short(tailnet.state)) { tailnet.connect() }
                useAppRow
            case .needsApproval:
                ValueRow(title: "Status", value: TailnetCopy.short(tailnet.state), dot: Palette.signal)
                useAppRow
            case .failed:
                ValueRow(title: "Status", value: "Not connected", dot: Palette.signal)
                ActionRow(title: "Try again") { tailnet.retry() }
                useAppRow
            }
        }
        .confirmationDialog(leaving == .useApp ? "Use the Tailscale app?" : "Sign out of Tailscale?",
                            isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } }), titleVisibility: .visible) {
            Button(leaving == .useApp ? "Use the App" : "Sign Out", role: .destructive) { tailnet.signOut() }
        } message: {
            Text(leaving == .useApp ? "Ship signs out of its own place on your tailnet. Connect in the Tailscale app, then open \(mac) again."
                                    : "This ends the connection to \(mac). To come back, sign in again.")
        }
        if let detail = TailnetCopy.detail(tailnet.state, device: device) {
            Footer(detail)
        } else if tailnet.state == .off {
            Footer("Ship uses the Tailscale app on this \(device) now. Connect here and it needs no VPN.")
        }
    }

    /// The app and Ship's own place are the two ways onto the tailnet, and Ship takes the app's whenever it has no place
    /// of its own: so this signs out of that. With no connection of its own to end, it does so without asking.
    private var useAppRow: some View {
        ActionRow(title: TailnetCopy.useApp) {
            if tailnet.state.isConnected { leaving = .useApp } else { tailnet.signOut() }
        }
    }

    // MARK: This device

    @ViewBuilder private var deviceRows: some View {
        SectionTitle("This \(device)")
        Rows {
            NavRow(title: Page.look.title, value: Look.shared.theme.title, swatch: Palette.accent) { show(.look) }
            ToggleRow(title: "Connect at launch", detail: "Ship opens to the last Mac you used", isOn: $connectAtLaunch)
            NavRow(title: Page.files.title) { show(.files) }
            NavRow(title: Page.recording.title, value: client.recording.phase == .recording ? "Recording" : nil) { show(.recording) }
            NavRow(title: Page.advanced.title) { show(.advanced) }
        }
    }

    // MARK: About

    @ViewBuilder private var aboutRows: some View {
        SectionTitle("About")
        Rows {
            ActionRow(title: "Take the tour", action: takeTour)
                .accessibilityHint(TourPolicy.takeTourHint(device: device))
            ActionRow(title: "What’s new", action: whatsNew)
                .accessibilityHint(TourPolicy.whatsNewHint)
            NavRow(title: Page.privacy.title) { show(.privacy) }
            NavRow(title: Page.licenses.title) { show(.licenses) }
            if let label = VersionLabel.shown {
                HStack(spacing: 8) {
                    Text("Version").foregroundStyle(Palette.text).accessibilityHidden(true)
                    Spacer(minLength: 8)
                    VersionLine(label: label).multilineTextAlignment(.trailing)
                }
                .padding(.vertical, 8)
                .rowFrame()
            }
        }
        if TailnetNode.isAvailable { Footer("Not affiliated with Tailscale Inc.") }
    }

    // MARK: - The pages

    @ViewBuilder private func rows(_ page: Page) -> some View {
        switch page {
        case .gestures: gesturesPage
        case .files: filesPage
        case .recording: recordingPage
        case .look: LookControls()
        case .advanced: advancedPage
        case .privacy: privacyPage
        case .licenses: licensesPage
        }
    }

    // MARK: Three-finger gestures

    /// What each gesture does on the Mac, and what the row does as an accessibility action: its one
    /// gesture, or, for the Spaces, one action each way (natural direction: a swipe left brings the
    /// Space on the right). The pinch opens Launchpad on macOS 14 and 15, from the same key.
    private static let gestureRows: [(symbol: String, gesture: String, action: String, does: [GestureRow.Action])] = [
        ("arrow.up", "Swipe up", "Mission Control", [GestureRow.Action(name: "Mission Control", gesture: .swipeUp)]),
        ("arrow.down", "Swipe down", "App Exposé", [GestureRow.Action(name: "App Exposé", gesture: .swipeDown)]),
        ("arrow.left.and.right", "Swipe left or right", "Spaces", [GestureRow.Action(name: "Space on the Right", gesture: .swipeLeft),
                                                                   GestureRow.Action(name: "Space on the Left", gesture: .swipeRight)]),
        ("arrow.down.right.and.arrow.up.left", "Pinch", "Apps", [GestureRow.Action(name: "Apps", gesture: .pinch)]),
        ("arrow.up.left.and.arrow.down.right", "Spread", "Show Desktop", [GestureRow.Action(name: "Show Desktop", gesture: .spread)]),
    ]

    @ViewBuilder private var gesturesPage: some View {
        Rows { ToggleRow(title: Page.gestures.title, isOn: $gesturesOn) }
        if gesturesOn, macTakesGestures {
            Rows {
                ForEach(Self.gestureRows, id: \.gesture) { row in
                    GestureRow(symbol: row.symbol, gesture: row.gesture, action: row.action, does: row.does) {
                        _ = client.sendGesture($0, fingers: 3)
                    }
                }
            }
            .padding(.top, 14)
            // VoiceOver keeps three-finger swipes and taps for itself, and no touch of them reaches Ship.
            Footer(voiceOver ? "VoiceOver keeps three-finger gestures for itself. Activate a row to do its gesture on \(mac)."
                             : "On the trackpad or over the picture. \(macFirst) does them with its own keyboard shortcuts, so one turned off in its Keyboard settings does nothing."
                   + (device == "iPad" ? " Four-finger swipes stay with iPadOS." : ""))
        } else if gesturesOn {
            Footer("Update Ship on \(mac) to use these.")
        }
    }

    // MARK: Files and clipboard

    @ViewBuilder private var filesPage: some View {
        let clipboard = ClipboardPolicy.hostTakes(client.hostClipboard)
        let sending = DeviceFilesCopy.rows(client.filesOffering)
        let getting = client.filesGetting
        if clipboard {
            SectionTitle("Clipboard")
            Rows {
                ToggleRow(title: "Share clipboard", isOn: $clipboardOn)
                    .onChange(of: clipboardOn) { _, _ in client.clipboardSwitchChanged() }
                if clipboardOn {
                    ToggleRow(title: "Paste right away", detail: "Paste goes in at \(mac)’s cursor", isOn: $pasteRightAway)
                    if ClipboardPolicy.hostTakesImages(client.hostClipboard) {
                        ToggleRow(title: "Include images", isOn: $clipboardImages)
                            .onChange(of: clipboardImages) { _, _ in client.clipboardImagesSwitchChanged() }
                    }
                    ClipboardPasteRow(client: client, title: ClipboardPolicy.Copy.rowTitle(mac: mac))
                }
            }
            if clipboardOn, let note = client.clipboardNote {
                Footer(note.text, warning: note.warning).accessibilityHidden(true)      // announced as it came
            }
        }
        if sending.shown {
            SectionTitle("Send to \(mac)", first: !clipboard)
            Rows {
                ActionRow(title: "Send files…", symbol: "doc") { filesPickerShown = true }
                    .disabled(!sending.enabled)
                    .accessibilityLabel(DeviceFilesCopy.sendFiles(mac: mac))
                ActionRow(title: "Send photos…", symbol: "photo.on.rectangle") { photosPickerShown = true }
                    .disabled(!sending.enabled)
                    .accessibilityLabel(DeviceFilesCopy.sendPhotos(mac: mac))
                if OutgoingFiles.holdsMoves(client.fileOut) {
                    ActionRow(title: "Stop sending", ink: Palette.danger, symbol: "xmark.circle") { client.cancelFiles() }
                }
            }
            if let out = client.fileOut {
                Footer(DeviceFilesCopy.panelLine(out, mac: mac, device: device), warning: DeviceFilesCopy.warns(out))
                    .accessibilityHidden(true)      // announced as it starts and ends
            } else if sending.enabled {
                Footer("They go to \(FilesCopy.defaultPlace), or the folder chosen in Ship on \(mac).")
            } else if let why = DeviceFilesCopy.footnote(client.filesOffering, mac: mac, device: device) {
                Footer(why)
            }
        }
        if getting != .hidden {
            SectionTitle("Get from \(mac)", first: !clipboard && !sending.shown)
            Rows {
                ActionRow(title: "Get files…", symbol: "arrow.down.doc") { client.getFiles() }
                    .disabled(getting != .yes)
                    .accessibilityLabel(DeviceFilesCopy.getFiles(mac: mac))
                ToggleRow(title: "Ask before receiving", isOn: $askBeforeReceiving)
                    .onChange(of: askBeforeReceiving) { _, _ in client.updateFilesContext() }
                ToggleRow(title: "Save photos and videos to Photos", isOn: Binding(get: { photosAutoSave }, set: { on in
                    guard on else { photosAutoSave = false; return }
                    PhotoSaver.ask { given in
                        photosAutoSave = given
                        photosDenied = !given
                    }
                }))
            }
            if let i = client.fileIn, DeviceFilesCopy.incomingEndShown(i) {
                Footer(DeviceFilesCopy.incomingTitle(i, mac: mac, device: device) + (DeviceFilesCopy.incomingDetail(i).map { ". \($0)" } ?? ""),
                       warning: DeviceFilesCopy.incomingWarns(i))
                    .accessibilityHidden(true)      // announced as it starts and ends
            } else if photosDenied {
                Footer(DeviceFilesCopy.photosLine(.denied), warning: true)
            } else {
                Footer("They are in the Files app, in On My \(device) › Ship.")
            }
        }
        if !clipboard, !sending.shown, getting == .hidden {
            Footer("Update Ship on \(mac) to share files and the clipboard.")
        }
    }

    // MARK: Recording

    /// Recording what streams (#284, docs/recording-plan.md): Settings closes for the count over the picture; Cancel and
    /// Stop are also pinned at the top of the sections while it runs (`recordingTopRow`).
    @ViewBuilder private var recordingPage: some View {
        let row = client.recordingRow
        let sound = RecordingPolicy.soundRow(macHasSound: client.macHasSound, sendAudio: client.settings.displayed?.sendAudio)
        let dimmed: Bool = { if case .startDimmed = row { return true } else { return false } }()
        Rows {
            ActionRow(title: Self.recordingTitle(row), ink: dimmed || row == .start ? Palette.accent : Palette.danger,
                      symbol: row == .start || dimmed ? "record.circle" : "stop.circle") {
                switch row {
                case .start:
                    client.startRecording()
                    if case .counting = client.recording.phase { close() }
                case .cancel:
                    client.stopRecording(.cancel)
                case .stop:
                    client.stopRecording(.stop)
                case .startDimmed:
                    break
                }
            }
            .disabled(dimmed)
            .accessibilityHint(dimmed ? RecordingPolicy.Copy.dimmedHint : "")
            if sound != .hidden {
                // Dimmed shows off, not its stored value: no sound can be recorded while Send Audio is off.
                ToggleRow(title: "Record sound", detail: sound == .dimmed ? "Needs Send audio" : nil,
                          isOn: sound == .dimmed ? .constant(false) : $recordSound)
                    .disabled(sound == .dimmed)
                    .onChange(of: recordSound) { _, _ in client.noteAction() }
            }
        }
        Footer((dimmed ? RecordingPolicy.Copy.dimmedHint + " " : "")
               + "Everything \(mac) shows is recorded, with what you type. The movie goes to Files, in On My \(device) › Ship › Recordings, until you delete it."
               + (RecordingPolicy.Copy.macShowsIt(recordings: client.hostRecordings) ? "" : " \(macFirst)’s menu won’t say that this \(device) is recording."))
    }

    static func recordingTitle(_ row: RecordingPolicy.Row) -> String {
        switch row {
        case .start, .startDimmed: return "Start recording"
        case .cancel: return "Cancel recording"
        case .stop: return "Stop recording"
        }
    }

    /// Over the sections while this window counts or records: Cancel, or Stop with the light's words under it; after a
    /// recording ends, its note in its place while the note lasts.
    @ViewBuilder private var recordingTopRow: some View {
        let r = client.recording
        switch r.phase {
        case .counting, .starting, .recording:
            let counting: Bool = { if case .counting = r.phase { return true } else { return false } }()
            let seconds: Double? = r.phase == .recording ? r.seconds ?? 0 : nil
            Rows {
                Button { client.stopRecording(counting ? .cancel : .stop) } label: {
                    HStack(spacing: 12) {
                        Circle().fill(Color.red).frame(width: 10, height: 10).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(counting ? "Cancel recording" : "Stop recording").fontWeight(.semibold).foregroundStyle(Palette.text)
                            if !counting {
                                Text(RecordingPolicy.Copy.topRow(seconds: seconds, bytes: r.bytes, minutesLeft: r.minutesLeft))
                                    .font(.footnote.monospacedDigit())
                                    .foregroundStyle(r.minutesLeft == nil ? Palette.muted : Palette.signal)
                            }
                        }
                    }
                    .padding(.vertical, 8)
                    .rowFrame()
                    .contentShape(Rectangle())
                }
                .buttonStyle(RowButtonStyle())
                .accessibilityLabel(counting ? RecordingPolicy.Copy.cancel
                                             : RecordingPolicy.Copy.topRowSpoken(seconds: seconds, bytes: r.bytes, minutesLeft: r.minutesLeft))
            }
            .padding(.bottom, 14)
        case .idle, .finishing:
            if let note = client.recordingNote {
                Footer(note.text, warning: note.warning).padding(.bottom, 12)
            }
        }
    }

    // MARK: Advanced

    @ViewBuilder private var advancedPage: some View {
        if let state = client.settings.host, let shown = client.settings.displayed {
            SectionTitle(macFirst)
            Rows {
                ToggleRow(title: "Favor speed over sharpness", detail: "Less delay when \(mac) is busy, with a softer picture",
                          since: client.settings.pendingSince(.prioritizeSpeed),
                          isOn: binding(shown.prioritizeSpeed) { HostSettingsChange(prioritizeSpeed: $0) })
                // Off and impossible on this host: disabled, the reason under it. On, it can always be turned off.
                ToggleRow(title: "Virtual display", detail: "The window you pick keeps moving while others cover it",
                          since: client.settings.pendingSince(.virtualDisplay),
                          isOn: binding(shown.virtualDisplay) { HostSettingsChange(virtualDisplay: $0) })
                    .disabled(!state.virtualDisplayAvailable && !shown.virtualDisplay)
                    .accessibilityHint(state.virtualDisplayNote ?? "")
                // The Virtual Desktop (docs/virtual-desktop-plan.md): set from a paired device alone (the ledger's rule 11).
                // No row for a Mac without it.
                if let vdesk = shown.virtualDesktop {
                    let paired = state.takesVirtualDesktop
                    ToggleRow(title: "Virtual desktop", detail: virtualDesktopDetail(state, on: vdesk),
                              since: client.settings.pendingSince(.virtualDesktop),
                              isOn: binding(vdesk) { HostSettingsChange(virtualDesktop: $0) })
                        .disabled(!paired || (state.virtualDesktopState?.available == false && !vdesk))
                    if let apps = shown.virtualDesktopApps {
                        ToggleRow(title: "Open apps on it", detail: "While you are on the virtual desktop",
                                  since: client.settings.pendingSince(.virtualDesktopApps),
                                  isOn: binding(apps) { HostSettingsChange(virtualDesktopApps: $0) })
                            .disabled(!paired || !vdesk)
                            .accessibilityLabel(VirtualDesktopWords.appsRow)
                    }
                }
            }
            if let note = state.virtualDisplayNote { Footer(note, warning: true) }
            if shown.virtualDesktop != nil {
                if !state.takesVirtualDesktop {
                    Footer(VirtualDesktopWords.unpaired(mac: mac), warning: true)
                } else if let note = state.virtualDesktopState?.note {
                    Footer(note, warning: true)
                }
            }
        }
        SectionTitle("Touch and picture", first: client.settings.host == nil).id(Self.advancedTouchID)
        Rows {
            ThumbnailHoldRow(seconds: thumbnailHold) { storedThumbnailHold = $0 }
            if PinchRouting.rotateRowShown(zoomOnMac: pinchZoomsMac, macTakesPinch: macTakesPinch) {
                ToggleRow(title: "Rotate with two fingers", detail: "In apps that rotate, such as Preview and Maps", isOn: $rotateOnMac)
            }
            if fullScreen != nil {
                ToggleRow(title: "Shake to show controls", detail: "Leaves full screen", isOn: $shakeShowsControls)
                    .onChange(of: shakeShowsControls) { _, on in
                        client.noteAction()
                        #if DEBUG
                        print("full screen: Shake to Show Controls \(on ? "on" : "off")")
                        #endif
                    }
            }
            if offersLargerPicture {
                ToggleRow(title: "Larger picture", detail: "Upright, a window takes the thumbnails’ place", isOn: $largerPicture)
            }
            if PhoneKeyboardLift.offered(phoneArrangement: DuoLayout.phoneArrangement) {
                ToggleRow(title: "Hide thumbnails while typing", isOn: $hideThumbnailsWhileTyping)
            }
        }
        SectionTitle("Keys", first: false).id(Self.advancedKeysID)
        Rows {
            ToggleRow(title: "Hold to lock modifiers", detail: "Hold ctrl, opt, cmd or shift to keep it on", isOn: $holdToLock)
            if MacKeyCommands.offered(isiOSAppOnMac: Self.onAMac) {
                ToggleRow(title: "Send ⌘ shortcuts to \(mac)", isOn: $macKeyCommands)
            }
        }
        // An iPhone has no Pencil.
        if device == "iPad" {
            SectionTitle("Apple Pencil", first: false).id(Self.advancedPencilID)
            Rows {
                ToggleRow(title: "Pressure and tilt", detail: PencilSettings.pressureFootnote(on: pencilOn, hostPencil: client.hostPencil, mac: mac),
                          isOn: $pencilOn)
                if PencilSettings(pressure: pencilOn).showsRowsUnder(hostPencil: client.hostPencil) {
                    ToggleRow(title: "Ignore fingers while drawing", isOn: $pencilIgnoresFingers)
                    ToggleRow(title: "Smooth lines", detail: "The line follows the tip a little behind", isOn: $pencilSmooths)
                    ToggleRow(title: "Brush outline while hovering", isOn: $pencilOutline)
                }
            }
        }
    }

    private func virtualDesktopDetail(_ state: HostSettingsState, on: Bool) -> String {
        guard on else { return "A desktop of its own for your devices" }
        guard let size = state.virtualDesktopState?.size.flatMap(VirtualDesktopState.parse) else { return "Tap Desktop to step to it" }
        return "Tap Desktop to step to it. " + VirtualDesktopWords.sizeLine(widthPt: size.widthPt, heightPt: size.heightPt, hz: state.virtualDesktopState?.hz)
    }

    // MARK: Support, privacy and licenses

    @ViewBuilder private var privacyPage: some View {
        SectionTitle("If something is wrong")
        Words("No picture: wake \(mac), and check that Ship in its menu bar says Screen Recording is on.")
        Words("Taps do nothing: on \(mac), turn on Ship in System Settings › Privacy & Security › Accessibility.")
        Words("The picture trails: choose a lower Quality. A relayed connection is slower than a direct one.")
        if PictureInPicture.supported { Words(PictureInPicturePolicy.Copy.support) }
        SectionTitle("Privacy", first: false)
        Words("Ship has no account, no ads and no analytics. The picture, what you type and what you copy travel only between this \(device) and \(mac), encrypted from end to end.")
        if TailnetNode.isAvailable {
            Words("Tailscale finds the way between them. It knows your devices’ names and addresses, as it does for every device on your tailnet, and can’t read what passes between them, even when it relays it.")
        }
        Words("This \(device) keeps the names and addresses of your Macs, a small picture of each one’s last window, and the key it paired with.")
        // Addresses to read, not to open: the app's sources hold no web address (Tests/checks/tailscale).
        if TailnetNode.isAvailable { Words("Tailscale’s own privacy policy is at tailscale.com/privacy-policy.") }
    }

    @ViewBuilder private var licensesPage: some View {
        SectionTitle("Ship")
        Words(Licenses.ship)
        Words(Licenses.apache)
        if TailnetNode.isAvailable {
            SectionTitle("Tailscale", first: false)
            Words("Ship contains Tailscale’s library and the open-source code it is built on. Ship is not made by Tailscale Inc.")
            // Lazy: a hundred kilobytes of text, laid out as it is reached.
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Licenses.notices) { notice in
                    SectionTitle(notice.title, first: false)
                    Words(notice.text)
                }
            }
        }
    }
}

private enum Licenses {
    static let ship = "Based on code copyright 2026 Noah Saffer, and changed since. Licensed under the Apache License, Version 2.0, and distributed “as is”, without warranties or conditions of any kind."
    /// The Apache License itself, and the texts that come with Tailscale's library and what it is built on: whole, as each
    /// asks. Files of the app (LICENSE, Tailscale/NOTICES.txt), read when their page opens.
    static let apache = text("LICENSE", nil)
    struct Notice: Identifiable { let id: Int, title: String, text: String }
    static let notices: [Notice] = text("NOTICES", "txt").components(separatedBy: "\n======== ").dropFirst().enumerated().map { i, part in
        let halves = part.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        return Notice(id: i, title: halves[0].replacingOccurrences(of: ": LICENSE", with: ""),
                      text: (halves.count > 1 ? halves[1] : "").trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static func text(_ name: String, _ ext: String?) -> String {
        Bundle.main.url(forResource: name, withExtension: ext).flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }
}

// MARK: - Rows

/// Every row is at least this tall, and a group's corners are half of it: a group of one row is a capsule, and what sits
/// in a corner (a switch, a button) shares its centre.
private enum RowMetrics {
    static let height: CGFloat = 52
    static let radius: CGFloat = 26
    static let inset: CGFloat = 18
}

/// A solid group of rows with a hairline between each two of them.
private struct Rows<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    if row.id != rows.first?.id {
                        Rectangle().fill(Color.white.opacity(0.09)).frame(height: 0.5).padding(.leading, RowMetrics.inset)
                    }
                    row
                }
            }
        }
        .background(Palette.row)
        .clipShape(RoundedRectangle(cornerRadius: RowMetrics.radius, style: .continuous))
    }
}

/// A title over a group. On a page, `first` says whether nothing is above it; a section's own room is over it already.
private struct SectionTitle: View {
    let text: String
    let first: Bool
    init(_ text: String, first: Bool = true) { self.text = text; self.first = first }
    var body: some View {
        Text(text)
            .font(.headline)
            .foregroundStyle(Palette.text)
            .lineLimit(2)
            .padding(.horizontal, RowMetrics.inset)
            .padding(.top, first ? 0 : 26)
            .padding(.bottom, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The words under a group; with a sign and in the signal's yellow for a problem.
private struct Footer: View {
    let text: String
    var warning = false
    init(_ text: String, warning: Bool = false) { self.text = text; self.warning = warning }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if warning { Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true) }
            Text(text)
        }
        .font(.footnote)
        .foregroundStyle(warning ? Palette.signal : Palette.muted)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, RowMetrics.inset)
        .padding(.top, 9)
    }
}

/// A paragraph to read, on the pages that are words.
private struct Words: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Palette.barLabel)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, RowMetrics.inset)
            .padding(.bottom, 10)
    }
}

/// A row's words: its title, the spinner of a change on its way, and one line under it where the title is not enough.
private struct RowTitle: View {
    let title: String
    var detail: String? = nil
    var since: Double? = nil
    var ink = Palette.text
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(title).foregroundStyle(ink)
                PendingSpinner(since: since)
            }
            if let detail {
                Text(detail).font(.footnote).foregroundStyle(Palette.muted)
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 8)
    }
}

/// Lit while a finger is down, dimmed while it can't be used.
private struct RowButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(enabled ? 1 : 0.45)
            .background(Color.white.opacity(configuration.isPressed ? 0.09 : 0))
    }
}

private struct ToggleRow: View {
    let title: String
    var detail: String? = nil
    var since: Double? = nil
    @Binding var isOn: Bool
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Toggle(isOn: $isOn) { RowTitle(title: title, detail: detail, since: since).opacity(enabled ? 1 : 0.45) }
            .tint(Palette.on)
            .rowFrame()
    }
}

/// Something to do: its words in the accent, or in the colour of what ends something.
private struct ActionRow: View {
    let title: String
    var detail: String? = nil
    var ink = Palette.accent
    var symbol: String? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                RowTitle(title: title, detail: detail, ink: ink)
                Spacer(minLength: 8)
                if let symbol { Image(systemName: symbol).foregroundStyle(ink).accessibilityHidden(true) }
            }
            .rowFrame()
            .contentShape(Rectangle())
        }
        .buttonStyle(RowButtonStyle())
    }
}

/// Opens a page.
private struct NavRow: View {
    let title: String
    var value: String? = nil
    var swatch: Color? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                RowTitle(title: title)
                Spacer(minLength: 8)
                if let swatch { Circle().fill(swatch).frame(width: 16, height: 16).accessibilityHidden(true) }
                if let value { Text(value).foregroundStyle(Palette.muted).lineLimit(1) }
                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Palette.muted.opacity(0.8))
                    .accessibilityHidden(true)
            }
            .rowFrame()
            .contentShape(Rectangle())
        }
        .buttonStyle(RowButtonStyle())
    }
}

/// Something to read: its value at the trailing edge, under its title when larger text leaves no room beside it.
private struct ValueRow: View {
    let title: String
    let value: String
    var dot: Color? = nil
    var body: some View {
        Beside {
            RowTitle(title: title)
        } value: {
            HStack(spacing: 7) {
                if let dot { Circle().fill(dot).frame(width: 8, height: 8).accessibilityHidden(true) }
                Text(value).foregroundStyle(Palette.muted).monospacedDigit()
            }
        }
        .rowFrame()
        .accessibilityElement(children: .combine)
    }
}

/// A choice: the whole row is the menu, its value at the trailing edge.
private struct AdaptiveRow<Value: Hashable>: View {
    let title: String
    let since: Double?
    @Binding var selection: Value
    let choices: [(Value, String)]
    let value: String
    var body: some View {
        Menu {
            Picker(title, selection: $selection) {
                ForEach(choices, id: \.0) { Text($0.1).tag($0.0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Beside {
                RowTitle(title: title, since: since)
            } value: {
                HStack(spacing: 6) {
                    Text(value).monospacedDigit()
                    Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.medium))
                }
                .foregroundStyle(Palette.accent)
            }
            .rowFrame()
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(RowButtonStyle())
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}

/// A title with its value beside it, or under it when they do not fit on a line.
private struct Beside<Title: View, Value: View>: View {
    @ViewBuilder let title: Title
    @ViewBuilder let value: Value
    /// Measured afresh when the text size changes: a menu left at the old size kept its row stacked.
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                title.fixedSize()
                Spacer(minLength: 12)
                value.lineLimit(1).fixedSize()
            }
            VStack(alignment: .leading, spacing: 0) {
                title
                value.fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading).padding(.bottom, 10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .id(typeSize)
    }
}

/// One gesture and what it does on the Mac: one VoiceOver element ("Swipe up, Mission Control").
/// A touch does nothing here; activated by VoiceOver, Voice Control or Switch Control (which cannot
/// make three-finger strokes, or keep them) it does its gesture: a button for one, a named action
/// each way for the Spaces.
private struct GestureRow: View {
    struct Action { let name: String; let gesture: TrackpadGestures.Gesture }
    let symbol: String
    let gesture: String
    let action: String
    let does: [Action]
    let perform: (TrackpadGestures.Gesture) -> Void
    var body: some View {
        if let only = does.first, does.count == 1 {
            row.accessibilityAddTraits(.isButton).accessibilityAction { perform(only.gesture) }
        } else {
            row.accessibilityActions {
                ForEach(does, id: \.name) { item in Button(item.name) { perform(item.gesture) } }
            }
        }
    }
    private var row: some View {
        Beside {
            HStack(spacing: 12) {
                Image(systemName: symbol).foregroundStyle(Palette.accent).frame(width: 24)
                RowTitle(title: gesture)
            }
        } value: {
            Text(action).foregroundStyle(Palette.muted)
        }
        .rowFrame()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(gesture), \(action)")
    }
}

/// How long a thumbnail is held for its window's controls (issue #113; ThumbnailHold): the length and the system's
/// stepper, a tenth of a second a press, counting whole tenths so no sum of presses drifts off the grid. For VoiceOver
/// one adjustable element, since the system's stepper reads as two buttons that say neither the row nor its value.
private struct ThumbnailHoldRow: View {
    let seconds: Double
    let set: (Double) -> Void
    var body: some View {
        Beside {
            RowTitle(title: "Thumbnail hold")
        } value: {
            HStack(spacing: 12) {
                Text(ThumbnailHold.valueText(seconds)).monospacedDigit().foregroundStyle(Palette.muted)
                Stepper("", value: Binding(get: { ThumbnailHold.tenths(seconds) }, set: { set(ThumbnailHold.seconds(tenths: $0)) }),
                        in: ThumbnailHold.tenthsRange)
                    .labelsHidden()
            }
        }
        .rowFrame()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ThumbnailHold.spokenTitle)
        .accessibilityValue(ThumbnailHold.spokenValue(seconds))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: set(ThumbnailHold.adjusted(seconds, up: true))
            case .decrement: set(ThumbnailHold.adjusted(seconds, up: false))
            @unknown default: break
            }
        }
    }
}

/// "Paste on ‹Mac›" with the system's Paste button (ClipboardPasteButton), which reads "Paste" with its hint.
private struct ClipboardPasteRow: View {
    @ObservedObject var client: StreamClient
    let title: String
    var body: some View {
        Beside { RowTitle(title: title) } value: { ClipboardPasteButton(client: client) }.rowFrame()
    }
}

/// A small spinner shown only once a pick has waited 300 ms for its answer: a quick Mac never
/// makes it flicker.
private struct PendingSpinner: View {
    let since: Double?
    @State private var shown = false
    var body: some View {
        ZStack {
            if shown { ProgressView().controlSize(.small).tint(Palette.muted) }
        }
        .frame(width: shown ? nil : 0)
        .accessibilityHidden(true)
        .task(id: since) {
            shown = false
            guard let since else { return }
            let wait = 0.3 - (ProcessInfo.processInfo.systemUptime - since)
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            if !Task.isCancelled { shown = true }
        }
    }
}

/// Something to know before touching anything, over the sections, with a button that picks what the Mac recommends.
private struct Callout: View {
    struct Action {
        let title: String
        let spoken: String
        let perform: () -> Void
    }
    let text: String
    var button: Action? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.signal).accessibilityHidden(true)
                Text(text).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            if let button {
                Button(action: button.perform) {
                    Text(button.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.deep)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(Palette.signal))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(button.spoken)
            }
        }
        .font(.subheadline)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: RowMetrics.radius, style: .continuous).fill(Palette.signal.opacity(0.13)))
        .accessibilityElement(children: .contain)
        .padding(.bottom, 14)
    }
}

private extension View {
    /// A row inside a group.
    func rowFrame() -> some View {
        frame(maxWidth: .infinity, minHeight: RowMetrics.height, alignment: .leading).padding(.horizontal, RowMetrics.inset)
    }

    /// This view with its top-leading corner at (x, y) of the leading-edge space (SettingsPane.Layout's), so right to
    /// left mirrors it. It takes no more room than that: what is beside it stays touchable.
    func paneAt(x: CGFloat, y: CGFloat) -> some View {
        padding(.leading, x).padding(.top, y)
    }
}

/// Where the rows scroll out of sight: a short fade under the title, so a row cut there reads as scrolled away, and a
/// longer one under the bar (`foot`), so that the words behind its glass never compete with its own.
private struct EdgeFade: View {
    let foot: CGFloat
    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom).frame(height: 10)
            Color.black
            if foot > 0 {
                LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.35), location: 0.45), .init(color: .clear, location: 0.8)],
                               startPoint: .top, endPoint: .bottom).frame(height: foot)
            }
        }
    }
}

/// iOS's own scroll edge effect stays off these scroll views: nothing of the system's lies over them, and `EdgeFade` is
/// their edge. DEBUG `-SillSettingsSystemEdge 1` leaves it on, for photos of what it does.
private struct SystemEdgeEffect: ViewModifier {
    private static var kept: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "SillSettingsSystemEdge")
        #else
        return false
        #endif
    }
    func body(content: Content) -> some View { content.scrollEdgeEffectHidden(!Self.kept, for: .all) }
}

/// DEBUG `-SillSettingsScrollArea 1`: each scroll view's frame drawn, an orange line just inside its edges, so a still
/// photo shows where a drag scrolls the rows. Never in a release build.
private struct ScrollAreaOutline: ViewModifier {
    private static var shown: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "SillSettingsScrollArea")
        #else
        return false
        #endif
    }
    func body(content: Content) -> some View {
        content.overlay {
            if Self.shown { Rectangle().strokeBorder(Color.orange, lineWidth: 2).allowsHitTesting(false).accessibilityHidden(true) }
        }
    }
}

/// DEBUG `-SillSettingsEnd 1`: the rows start scrolled to their end and stay there as their size settles after the first
/// layout.
private struct StartAnchor: ViewModifier {
    let atEnd: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if atEnd {
            content.defaultScrollAnchor(.bottom, for: .initialOffset).defaultScrollAnchor(.bottom, for: .sizeChanges)
        } else {
            content
        }
    }
}

/// Whether Advanced offers Larger picture: the stream screen's say, true on an iPhone without a hinge whose picture it
/// makes larger (`PhonePortraitLayout.offersLargerPicture`); false everywhere else, the iPhone Duo and an iPad included,
/// and on an iPhone that Display Zoom makes 320 pt wide.
private struct LargerPictureOfferedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var largerPictureOffered: Bool {
        get { self[LargerPictureOfferedKey.self] }
        set { self[LargerPictureOfferedKey.self] = newValue }
    }
}
