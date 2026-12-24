import AppKit
import Combine
import SwiftUI
import SillHostCore
import StreamProtocol

/// One Settings tab: a grouped Form, 520 pt wide. The controls bind straight to
/// `settings.config`, whose didSet is the one path to the host (see HostSettings).
struct SettingsPane: View {
    let tab: SettingsTab
    let model: AppModel
    /// The previews: the clipboard section with macOS's answer as given, never read from this Mac.
    var previewClipboardAccess: ClipboardPolicy.MacAccess?
    /// …and Streaming with this host status.
    var previewStatus: HostStatusSnapshot?

    var body: some View {
        Group {
            switch tab {
            case .general: GeneralPane(model: model, settings: model.settings, previewClipboardAccess: previewClipboardAccess)
            case .devices: LiveDevicesPane(model: model, settings: model.settings)
            case .streaming: StreamingPane(model: model, settings: model.settings, previewStatus: previewStatus)
            case .privacy: LivePrivacyPane(model: model, settings: model.settings)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        // Permissions and the login item change behind Sill's back, in System Settings. Re-read
        // them once a second, only while a tab that shows them is on screen, and when Sill becomes active; an
        // idle Sill with Settings closed wakes for nothing. Devices and Streaming follow the host's
        // status, which is pushed, so they poll nothing.
        .task(id: model.visibleSettingsTab == tab) {
            // Devices on screen: whether the macOS firewall blocks Sill, asked again (FirewallCheck).
            if model.visibleSettingsTab == tab, tab == .devices { model.coordinator?.checkFirewall() }
            guard model.visibleSettingsTab == tab, tab == .general || tab == .privacy else { return }
            while !Task.isCancelled {
                model.permissions.refresh()
                model.loginItem.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.permissions.refresh()
            model.loginItem.refresh()
            // Back from Terminal with the command run: the firewall's lines follow.
            if model.visibleSettingsTab == tab, tab == .devices { model.coordinator?.checkFirewall() }
        }
    }
}

/// Footer text the way System Settings sets it: small, secondary, from the leading edge. One sentence; what else there
/// is to know (`more`) opens from Learn More, so a pane stays short and nothing is left unsaid.
struct Footnote: View {
    let text: String
    let more: [String]
    init(_ text: String, more: String...) { self.text = text; self.more = more }
    @State private var showsMore = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(text)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
            if !more.isEmpty {
                Button("Learn More…") { showsMore = true }
                    .buttonStyle(.link)
                    .popover(isPresented: $showsMore, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(more, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
                        }
                        .font(.callout)
                        .frame(width: 340, alignment: .leading)
                        .padding(16)
                    }
            }
        }
        .font(.footnote)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The one sign of how something stands: green and working, yellow and waiting for the person, grey and quiet. Its
/// words are always beside it, so the colour never says anything alone.
struct StateSymbol: View {
    enum Kind { case good, needsYou, quiet }
    let kind: Kind
    init(_ kind: Kind) { self.kind = kind }

    var body: some View {
        switch kind {
        case .good: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityHidden(true)
        // The system's own yellow sign, its mark dark on it in light and dark.
        case .needsYou: Image(systemName: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor).accessibilityLabel("Needs attention")
        case .quiet: Image(systemName: "circle.dashed").foregroundStyle(.secondary).accessibilityHidden(true)
        }
    }
}

/// A problem line with its sign.
struct Warning: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            StateSymbol(.needsYou)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A system error message inside a sentence of ours: without its own full stop.
func withoutFullStop(_ text: String) -> String {
    text.hasSuffix(".") ? String(text.dropLast()) : text
}

// MARK: General

private struct GeneralPane: View {
    let model: AppModel
    @Bindable var settings: HostSettings
    var previewClipboardAccess: ClipboardPolicy.MacAccess?

    /// Sill.app outside Applications: the login item and the permissions follow the copy that asked.
    private static let misplaced = AppModel.bundled && !Bundle.main.bundlePath.hasPrefix("/Applications/")

    var body: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: Binding(get: { model.loginItem.isOn }, set: { model.loginItem.set($0) }))
                    .disabled(!model.loginItem.available)
                if !model.loginItem.available {
                    Text("Available when Ship runs from its app bundle.").foregroundStyle(.secondary)
                } else if model.loginItem.needsApproval {
                    LabeledContent("Waiting for your approval") {
                        Button("Approve in System Settings…") { model.loginItem.openSystemSettings() }
                    }
                }
                if let error = model.loginItem.error { Warning(error) }
                if Self.misplaced {
                    Warning("Move Ship to Applications and keep one copy: its permissions and login item follow the copy you open.")
                        .help(Bundle.main.bundlePath)
                }
            }
            // The clipboard both ways (HostClipboard): at once, no restart. Each device has its own
            // switch too. macOS's answer is read with the permissions (once a second while this pane
            // shows, and when Sill becomes active), never in a preview.
            ClipboardSection(shareClipboard: $settings.config.shareClipboard,
                             images: $settings.config.shareClipboardImages,
                             access: previewClipboardAccess ?? model.permissions.clipboardAccess,
                             allow: { model.permissions.allowClipboard() })
            // Files from devices (FileHub, docs/files-plan.md §9): at once, no restart; off stops every transfer.
            FilesSection(shareFiles: $settings.config.shareFiles, folderPath: $settings.config.filesFolder,
                         removableVolumes: model.permissions.removableVolumes)
            Section {
                LabeledContent("Welcome window") {
                    Button("Show") { model.showWelcome?() }
                }
                LabeledContent("Log") {
                    HStack(spacing: 8) {
                        Button("Show") { model.showLog?() }
                        Button("Show in Finder") {
                            if let url = HostLog.shared.fileURL { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                        }
                        .disabled(HostLog.shared.fileURL == nil)
                    }
                }
                // A way out when the status item is hidden (a crowded menu bar, the notch).
                LabeledContent("Ship \(AppModel.version) (\(AppModel.build))") {
                    Button("Quit Ship") { NSApp.terminate(nil) }
                }
            } footer: {
                Footnote("Free and open source.")
            }
        }
    }
}

// MARK: Firewall

/// The macOS firewall keeps devices out (FirewallRule; a user's report of 2026-10-29), in Settings › Devices and in a
/// permission row's style: what it blocks and why that matters, then the Terminal command that
/// unblocks Sill, the running executable's path in it, with Copy; or, for Block all incoming
/// connections, where to turn it off. Nothing while the firewall lets devices in. Sill never runs the
/// command itself (it needs an administrator). Drawn alone in the previews in each verdict.
struct FirewallSection: View {
    let verdict: FirewallRule.Verdict
    @State private var copied = false

    var body: some View {
        if let line = FirewallRule.Copy.paneLine(verdict) {
            let command = FirewallRule.Copy.command(verdict)
            Section {
                LabeledContent {
                    HStack(spacing: 6) {
                        StateSymbol(.needsYou)
                        if let command {
                            Button(copied ? "Copied" : "Copy") { copy(command) }
                                .help("Copies the command, to paste into Terminal")
                        }
                    }
                } label: {
                    Text("Firewall")
                    Text(line)
                }
                if let lines = FirewallRule.Copy.commandLines(verdict) {
                    // A line for the tool and one for each option, never "--" over "unblockapp".
                    Text(verbatim: lines.joined(separator: "\n"))
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(command ?? "")
                }
            }
        }
    }

    /// The command onto the clipboard, and "Copied" on the button for 2 s (VoiceOver hears it).
    private func copy(_ command: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
        copied = true
        AccessibilityNotification.Announcement("Copied").post()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }
}

// MARK: Clipboard

/// Share clipboard with devices (HostClipboard, docs/clipboard-plan.md): the switch and its footnote,
/// Include images under it (`HostConfig.shareClipboardImages`, the Mac owner's say on images: indented,
/// with its words, dimmed while the switch above is off), and while the switch is on and macOS does not
/// allow every read Sill makes on its own (ClipboardPolicy.MacAccess), why what is copied here stays on
/// this Mac and the way to allow it. Drawn alone in the previews in each of macOS's answers (DebugHooks).
struct ClipboardSection: View {
    @Binding var shareClipboard: Bool
    @Binding var images: Bool
    let access: ClipboardPolicy.MacAccess
    var allow: () -> Void = {}

    var body: some View {
        Section {
            Toggle("Share clipboard with devices", isOn: $shareClipboard)
            // The form draws the second line as the switch's description, under its title.
            Toggle(isOn: $images) {
                Text(ClipboardPolicy.Copy.macImagesTitle)
                Text(ClipboardPolicy.Copy.macImagesFootnote)
            }
            .padding(.leading, 18)
            .disabled(!shareClipboard)
            if shareClipboard, let warning = ClipboardPolicy.Copy.macAccessWarning(access) {
                VStack(alignment: .leading, spacing: 6) {
                    Warning(warning)
                    if let hint = ClipboardPolicy.Copy.macAccessHint(access) {
                        Text(hint)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button(ClipboardPolicy.Copy.macAccessButton, action: allow)
                }
            }
        } footer: {
            Footnote("Copy on one, paste on the other.", more: ClipboardPolicy.Copy.macFootnote)
        }
    }
}

// MARK: Files

/// Share files with devices (FileHub, docs/files-plan.md §9): the switch, where files from devices are kept
/// (Downloads › Sill unless another folder is chosen), Show in Finder, Other Folder… and, with another folder,
/// the way back to Downloads › Sill, and the footnote. Sill never opens or reveals a file by itself; Show in
/// Finder is the Mac's person's own click. The Open panel is `begin`, never `runModal` (the modal-loop rule),
/// and a folder that is a link or that Sill cannot write is refused here, its reason inline (never an alert).
struct FilesSection: View {
    @Binding var shareFiles: Bool
    /// `HostConfig.filesFolder`: a folder's path, nil for Downloads › Sill.
    @Binding var folderPath: String?
    /// Removable Volumes as last read (PermissionsModel): while it is refused, a folder on another disk says so.
    var removableVolumes = RemovableVolumesPermission.Access.allowed
    @State private var refusal: String?

    private var folder: URL { folderPath.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? FileStore.defaultDestination }

    var body: some View {
        Section {
            Toggle("Share files with devices", isOn: $shareFiles)
            LabeledContent("Save them in") {
                Menu(folderPath == nil ? FilesCopy.defaultPlace : folder.lastPathComponent) {
                    Button("Show in Finder") {
                        try? FileStore(destination: folder).prepare()
                        NSWorkspace.shared.activateFileViewerSelecting([folder])
                    }
                    Button("Other Folder…") { chooseFolder() }
                    if folderPath != nil {
                        Button("Use \(FilesCopy.defaultPlace)") { folderPath = nil; refusal = nil }
                    }
                }
                .fixedSize()
            }
            if let refusal { Warning(refusal) }
            if let refused = RemovableVolumesPermission.filesWarning(folderPath: folderPath, access: removableVolumes) {
                Warning(refused)
            }
        } footer: {
            Footnote("Send files from your iPhone or iPad to this Mac.",
                     more: "Files from devices are marked as downloaded, so macOS checks them before they open.", "None arrive while this Mac is locked.")
        }
    }

    /// The Mac's person picks the folder: their choice is what lets Sill write there.
    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = false
        panel.prompt = "Choose"
        panel.message = "Choose where Ship saves files from your iPhone and iPad."
        panel.directoryURL = folder.deletingLastPathComponent()
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            if let why = FileStore.refusal(forFolder: url) { refusal = why; return }
            refusal = nil
            folderPath = url.standardizedFileURL == FileStore.defaultDestination.standardizedFileURL ? nil : url.path
        }
    }
}

// MARK: Streaming

/// The picture (one Quality and one Resolution, for every connection), the sound, and the display a device's window or
/// desktop is on.
private struct StreamingPane: View {
    let model: AppModel
    @Bindable var settings: HostSettings
    /// The previews' status in place of the host's (DebugHooks).
    var previewStatus: HostStatusSnapshot?
    @State private var retrying = false

    var body: some View {
        let snapshot = previewStatus ?? model.coordinator?.status.snapshot ?? HostStatusSnapshot()
        Form {
            Section {
                Picker("Quality", selection: $settings.config.quality) {
                    ForEach(QualityPreset.allCases) { Text($0.title).tag($0.rawValue) }
                    if QualityPreset(rawValue: settings.config.quality) == nil {
                        Text(QualityPreset.title(forBitrate: settings.config.quality)).tag(settings.config.quality)
                    }
                }
                Picker("Resolution", selection: $settings.config.resolution) {
                    Text("Retina").tag(CGFloat(2))
                    Text("Standard").tag(CGFloat(1))
                }
                Picker("Frame rate", selection: $settings.config.maxFPS) {
                    Text("Up to 60 fps").tag(60)
                    Text("Up to 120 fps").tag(120)
                }
                Toggle("Prioritize speed over sharpness", isOn: $settings.config.prioritizeSpeed)
                if let link = snapshot.devices.compactMap(\.link).first { Warning(StatusText.linkLine(link)) }
                if snapshot.softwareEncoder {
                    Warning(snapshot.hardwareEncoderStuck
                            ? "The hardware encoder is stuck, so streams use the software encoder: up to 60 fps at Standard resolution. Restarting the Mac fixes this."
                            : "The hardware encoder is busy or not answering, so streams use the software encoder: up to 60 fps at Standard resolution. Ship switches back by itself once it keeps up again.")
                }
            } footer: {
                Footnote("Your devices always stream at these, wherever they are.",
                         more: "Ship doesn’t lower them for a slow connection. When one can’t keep up, the Mac and the device say so, and you choose. A device can change them too.",
                         "Each device asks for its own screen’s rate, up to the limit here. Quality is per 60 fps; a 120 fps stream gets twice as much. \(QualityPreset.fastLinkNote)",
                         "Prioritizing speed lowers latency when the Mac is busy, at a softer picture. A change restarts the stream for a moment.")
            }
            // The Mac's sound (docs/audio-plan.md §6), a beta: its switch and its footnote say so. A device's
            // Settings panel turns it on and off too, for every device, and mutes it for that device alone
            // (Q8 as Noah revised it on 2026-10-27).
            Section {
                Toggle("Send audio (beta)", isOn: $settings.config.sendAudio)
                if settings.config.sendAudio, let problem = snapshot.audio?.problem {
                    Warning("Ship \(problem). The picture is unaffected.")
                }
            } footer: {
                Footnote("Your devices play the sound of what you stream, and so does this Mac.",
                         more: "You hear all of the streamed window’s app, or every app for the Desktop. Nothing is recorded.",
                         "Your iPhone or iPad can turn this on or off from Ship’s settings there, and mute it for itself alone.")
            }
            // A device's microphone as Ship Microphone (docs/iphone-mic-camera-plan.md): the switch, and while it is on,
            // what Ship Microphone needs and the button that does it.
            MicrophoneSection(on: $settings.config.deviceMicrophone, state: snapshot.microphoneSetup ?? .unavailable,
                              busy: model.microphoneInstaller.busy, failure: model.microphoneInstaller.failure,
                              mayEcho: DarkenPolicy.Speakers.callWarns(model.permissions.systemAudio)) { action in
                model.microphoneInstaller.run(action)
            }
            CameraSection(on: $settings.config.deviceCamera, state: snapshot.cameraSetup ?? .unavailable,
                          busy: model.cameraInstaller.busy, failure: model.cameraInstaller.failure) { model.cameraInstaller.run($0) }
            Section {
                Toggle("Stream from a virtual display", isOn: $settings.config.virtualDisplay)
                if let trouble = displayTrouble(snapshot) {
                    LabeledContent {
                        if canRetry(snapshot) {
                            Button("Try Again") { retry(guardHeld: snapshot.displayMakeHeld) }
                                .disabled(retrying || model.coordinator == nil)
                        }
                    } label: {
                        Warning(trouble)
                    }
                }
                if settings.config.virtualDisplay, let failure = snapshot.lastStageFailure {
                    Text("The last window streamed where it was: \(failure).").foregroundStyle(.secondary)
                }
                // A Mac with no working screen (PR #200, #61, #298): Sill's own display, on by default (Noah on #61), with a
                // switch of its own (Noah, 2026-11-18), apart from the one above, which is the windows'. A row while the
                // display exists.
                Toggle("Make a display when this Mac has no screen", isOn: $settings.config.headlessDisplay)
                if let line = StatusText.sillDisplayLine(snapshot.sillDisplay, showing: snapshot.stream?.onSillDisplay == true) {
                    LabeledContent("Ship’s display") {
                        Text(line).multilineTextAlignment(.trailing)
                    }
                }
            } header: {
                Text("Displays")
            } footer: {
                Footnote("The window you pick moves to a display made for your device, and comes back when you stop.",
                         more: "On a display of its own the window keeps updating when others cover it, and its text is drawn at your device’s scale. It uses a private macOS interface (CGVirtualDisplay): if a macOS update breaks it, Ship streams the window where it is.",
                         StatusText.noScreenFootnote)
            }
            // The Virtual Desktop (phase 2b of docs/virtual-desktop-plan.md as revised 2026-11-18; HostConfig.virtualDesktop, off
            // by default): a desktop of Sill's own after this Mac's screens, its size and rate by default the device's (Noah,
            // 2026-11-18), which the person may choose instead ("allow the user to select resolution"); its status.
            VirtualDesktopSection(on: $settings.config.virtualDesktop, apps: $settings.config.virtualDesktopApps,
                                  wait: $settings.config.virtualDesktopWait,
                                  size: $settings.config.virtualDesktopSize, hz: $settings.config.virtualDesktopHz, snapshot: snapshot,
                                  accessibility: model.permissions.accessibility,
                                  tryAgain: model.coordinator.map { c in { c.tryDisplaysAgain() } },
                                  known: settings.knownDevices)
        }
    }

    private func retry(guardHeld: Bool) {
        retrying = true
        Task { @MainActor in
            // The guard for #380 first: it holds every display Sill makes.
            if guardHeld { model.coordinator?.tryDisplaysAgain() } else { await model.coordinator?.retryVirtualDisplay() }
            retrying = false
        }
    }

    /// Why no virtual display can be made, while the switch for one is on; nil while one can.
    private func displayTrouble(_ s: HostStatusSnapshot) -> String? {
        if s.displayMakeHeld { return StatusText.displayGuardHeld }
        guard settings.config.virtualDisplay else { return nil }
        if s.virtualDisplayAPIMissing, let problem = s.virtualDisplayProblem {
            return "Virtual displays aren’t available on this version of macOS: \(problem)"
        }
        // The two permissions have a line of their own in the menu and in Privacy.
        guard model.permissions.allGranted, let problem = s.virtualDisplayProblem else { return nil }
        return "Off until you try again: \(problem)"
    }

    /// A run-level disable (the system removed the display too often) can be retried; a missing
    /// API or permission cannot. The guard for #380 (DisplayMakeGuard) is lifted by Try Again alone.
    private func canRetry(_ s: HostStatusSnapshot) -> Bool {
        if s.displayMakeHeld { return true }
        if s.virtualDisplayAPIMissing { return false }
        return s.virtualDisplayProblem != nil && model.permissions.allGranted
    }
}

/// Settings › Streaming's Virtual Desktop section: the switch, and while it is on the size and rate the person may choose (This device by
/// default), and what it is doing now (VirtualDesktopWords: every sentence that names it). Resolution's Custom… (part B of
/// 2026-11-25; Noah, 2026-11-24: custom sizes and rates "up to 2x native resolution of device panel and 120Hz"): a width
/// and a height in pixels, Retina or not, a rate of 24 to 120 Hz (none: the device's), refused with one sentence over the
/// largest budget among the devices this Mac knows (VirtualDesktopBudget), each known device's line beside it (as it is,
/// or scaled for it), and what this Mac's encoder carries of the size in use (`encoderNote`). Under the switch, Open apps on
/// the Virtual Desktop (HostConfig.virtualDesktopApps, on by default; Noah, 2026-11-29): only while the Virtual Desktop is
/// on, which it needs, as every row here. Under it, Keep it after no device shows it (HostConfig
/// .virtualDesktopWait: 5 seconds by default, or 30; Noah, 2026-11-29), in the form of Settings › Privacy's Stay dark after
/// the last device leaves; the footnote and the status say the wait chosen.
struct VirtualDesktopSection: View {
    @Binding var on: Bool
    @Binding var apps: Bool
    @Binding var wait: HostConfig.VirtualDesktopWait
    @Binding var size: String
    @Binding var hz: Int
    let snapshot: HostStatusSnapshot
    let accessibility: Bool
    /// The coordinator's Try Again for the guard for #380; nil without one (the previews).
    let tryAgain: (() -> Void)?
    /// The devices this Mac knows (HostSettings.knownDevices), for Custom…'s ceiling and lines.
    var known: [VirtualDesktopBudget.Device] = []

    /// Custom…'s fields: what is typed, before Use This Size takes it.
    @State private var customOpen: Bool
    @State private var widthText: String
    @State private var heightText: String
    @State private var retina: Bool
    @State private var rateText: String

    /// Custom…'s tag in the Resolution picker.
    static let customTag = "custom"

    /// `draft`: Custom…'s fields as given (the previews: width, height, Retina, rate; "" for one not typed); nil: from the
    /// size in use when it is one typed, else empty.
    init(on: Binding<Bool>, apps: Binding<Bool>, wait: Binding<HostConfig.VirtualDesktopWait>, size: Binding<String>, hz: Binding<Int>,
         snapshot: HostStatusSnapshot, accessibility: Bool, tryAgain: (() -> Void)?, known: [VirtualDesktopBudget.Device] = [],
         draft: (width: String, height: String, retina: Bool, hz: String)? = nil) {
        _on = on; _apps = apps; _wait = wait; _size = size; _hz = hz
        self.snapshot = snapshot; self.accessibility = accessibility; self.tryAgain = tryAgain; self.known = known
        let typed = Self.isCustom(size.wrappedValue) ? VirtualDesktopBudget.fields(size.wrappedValue) : nil
        _customOpen = State(initialValue: draft != nil || typed != nil)
        _widthText = State(initialValue: draft?.width ?? typed.map { String($0.width) } ?? "")
        _heightText = State(initialValue: draft?.height ?? typed.map { String($0.height) } ?? "")
        _retina = State(initialValue: draft?.retina ?? typed?.retina ?? true)
        _rateText = State(initialValue: draft?.hz ?? (typed != nil && hz.wrappedValue != 0 ? String(hz.wrappedValue) : ""))
    }

    var body: some View {
        Section {
            Toggle(VirtualDesktopWords.macSwitch, isOn: $on)
            if on {
                Toggle(VirtualDesktopWords.appsMacSwitch, isOn: $apps)
                Picker(VirtualDesktopWords.waitMacPicker, selection: $wait) {
                    ForEach(HostConfig.VirtualDesktopWait.allCases, id: \.self) { choice in
                        Text(VirtualDesktopWords.waitChoice(seconds: choice.rawValue)).tag(choice)
                    }
                }
                Picker("Resolution", selection: resolution) {
                    ForEach(VirtualDesktopSize.choiceIDs, id: \.self) { id in
                        Text(Self.sizeTitle(id)).tag(id)
                    }
                    Text("Custom…").tag(Self.customTag)
                }
                if customOpen {
                    customEntry
                } else {
                    Picker("Refresh Rate", selection: $hz) {
                        ForEach(Self.rates(including: hz), id: \.self) { hz in
                            Text(VirtualDesktopSize.rateWords(hz)).tag(hz)
                        }
                    }
                }
                LabeledContent("Status") {
                    HStack(spacing: 8) {
                        Text(statusText).multilineTextAlignment(.trailing)
                        // The guard for #380 holds every display Sill makes: Try Again lifts it.
                        if snapshot.displayMakeHeld {
                            Button("Try Again") { tryAgain?() }
                                .disabled(tryAgain == nil)
                        }
                    }
                }
            }
        } header: {
            Text(VirtualDesktopWords.name)
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if on, !customOpen, Self.wide(size) { Footnote(VirtualDesktopWords.wideFootnote) }
                Footnote("A desktop of your device’s own size, after this Mac’s screens.",
                         more: VirtualDesktopWords.macFootnote(seconds: wait.rawValue), VirtualDesktopWords.appsMacFootnote,
                         VirtualDesktopWords.pickersFootnote)
            }
        }
    }

    /// Resolution's selection: the size in use, or Custom… while its fields show; Custom… fills them from the size in use.
    private var resolution: Binding<String> {
        Binding(get: { customOpen ? Self.customTag : size },
                set: { pick in
                    if pick == Self.customTag {
                        if let f = VirtualDesktopBudget.fields(size) {
                            widthText = String(f.width); heightText = String(f.height); retina = f.retina
                        }
                        rateText = hz == 0 ? "" : String(hz)
                        customOpen = true
                    } else {
                        customOpen = false
                        size = pick
                    }
                })
    }

    /// Custom…'s fields, its one sentence or its lines, and Use This Size.
    @ViewBuilder private var customEntry: some View {
        // Each field's word as its placeholder, inside it: a Form's TextField would put its title in the label column.
        LabeledContent("Size") {
            HStack(spacing: 6) {
                TextField("Width", text: $widthText, prompt: Text("Width")).labelsHidden().frame(width: 72).multilineTextAlignment(.trailing)
                Text("×")
                TextField("Height", text: $heightText, prompt: Text("Height")).labelsHidden().frame(width: 72).multilineTextAlignment(.trailing)
                Text("pixels")
            }
        }
        Toggle("Retina (half as many points each way)", isOn: $retina)
        LabeledContent("Refresh Rate") {
            HStack(spacing: 6) {
                TextField("Device’s", text: $rateText, prompt: Text("Device’s")).labelsHidden().frame(width: 72).multilineTextAlignment(.trailing)
                Text("Hz")
            }
        }
        let typed = entry
        LabeledContent {
            Button("Use This Size") {
                if case .success(let e) = typed {
                    size = VirtualDesktopSize.id(e.size)
                    hz = e.hz
                }
            }
            .disabled(!typed.ok || inUse)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(lines(typed).enumerated()), id: \.offset) { _, line in
                    Text(line).font(.callout).foregroundStyle(typed.ok ? Color.secondary : Color.red)
                }
            }
        }
    }

    /// What is typed, judged: the size and rate, or why not (VirtualDesktopBudget.entry), the ceiling the largest budget
    /// among the devices this Mac knows. A rate left empty is the device's.
    private var entry: Result<(size: VirtualDesktopSize.Size, hz: Int), VirtualDesktopBudget.Refusal> {
        let rate = rateText.trimmingCharacters(in: .whitespaces)
        return VirtualDesktopBudget.entry(width: Int(widthText.trimmingCharacters(in: .whitespaces)),
                                          height: Int(heightText.trimmingCharacters(in: .whitespaces)), retina: retina,
                                          hz: rate.isEmpty ? 0 : Int(rate), ceiling: VirtualDesktopBudget.ceiling(known: known))
    }

    /// The entry is the size and rate in use already.
    private var inUse: Bool {
        if case .success(let e) = entry { return VirtualDesktopSize.id(e.size) == size && e.hz == hz }
        return false
    }

    /// Beside the entry: its one sentence when it is refused (nothing typed yet: what may be typed); else each device this
    /// Mac knows as it gets it, and what this Mac's encoder carries of it once it is in use and Sill has looked.
    private func lines(_ typed: Result<(size: VirtualDesktopSize.Size, hz: Int), VirtualDesktopBudget.Refusal>) -> [String] {
        let ceiling = VirtualDesktopBudget.ceiling(known: known)
        switch typed {
        case .failure(.missing) where widthText.isEmpty && heightText.isEmpty:
            return [VirtualDesktopBudget.upTo(ceiling, known: known)]
        case .failure(let r):
            return [VirtualDesktopBudget.sentence(r, known: known)]
        case .success(let e):
            let w = e.size.widthPt * e.size.scale, h = e.size.heightPt * e.size.scale
            var out = known.isEmpty ? [VirtualDesktopBudget.upTo(ceiling, known: [])]
                                    : known.map { VirtualDesktopBudget.deviceLine(width: w, height: h, hz: e.hz, device: $0, among: known) }
            let key = VirtualDesktopSize.id(e.size) + ":\(e.hz)"
            if snapshot.virtualDesktop.encoderFor == key, let enc = snapshot.virtualDesktop.encoder,
               let note = VirtualDesktopBudget.encoderNote(width: w, height: h, hz: e.hz, encoder: enc) {
                out.append(note)
            }
            return out
        }
    }

    /// A size typed (Custom…'s), not This device, the main display's or one of the list's.
    static func isCustom(_ id: String) -> Bool {
        !VirtualDesktopSize.choiceIDs.contains(id) && VirtualDesktopSize.custom(id) != nil
    }

    /// The Refresh Rate picker's rates: the list's, and a rate typed in Custom… while it is the one in use.
    static func rates(including hz: Int) -> [Int] {
        VirtualDesktopSize.rateChoices.contains(hz) || !VirtualDesktopSize.rateAllowed(hz) ? VirtualDesktopSize.rateChoices
            : VirtualDesktopSize.rateChoices + [hz]
    }

    /// "Match the device", "Same as main display (1512 × 982)", "1920 × 1080 (Retina)".
    private static func sizeTitle(_ id: String) -> String {
        guard id == VirtualDesktopSize.mainChoice, let mode = CGDisplayCopyDisplayMode(CGMainDisplayID()), mode.width > 0,
              let main = VirtualDesktopSize.main(points: CGSize(width: mode.width, height: mode.height),
                                                 scale: max(1, Int((Double(mode.pixelWidth) / Double(mode.width)).rounded())))
        else { return VirtualDesktopSize.words(id) }
        return VirtualDesktopSize.words(id) + " (\(main.widthPt) × \(main.heightPt))"
    }

    /// A chosen size more than 4096 pixels wide (some Macs' encoders take none).
    private static func wide(_ id: String) -> Bool {
        if case .fixed(let s)? = VirtualDesktopSize.choice(id) { return s.widthPt * s.scale > 4096 }
        return false
    }

    /// What it is doing now: shown, made, or why it cannot be made; without Accessibility, that its windows stay where
    /// macOS puts them.
    private var statusText: String {
        let vd = snapshot.virtualDesktop
        if snapshot.displayMakeHeld { return StatusText.displayGuardHeld }
        if let note = vd.note { return note }
        if let d = snapshot.sillDisplay, d.virtualDesktop {
            return VirtualDesktopWords.status(widthPt: d.widthPt, heightPt: d.heightPt, hz: d.hz, device: d.device, shown: vd.shown,
                                              seconds: wait.rawValue)
        }
        if !accessibility { return VirtualDesktopWords.withoutAccessibility }
        return VirtualDesktopWords.available
    }
}

private extension Result {
    var ok: Bool { if case .success = self { return true } else { return false } }
}
