import AppKit
import SwiftUI
import SillHostCore
import StreamProtocol

/// Test hooks, read from the launch arguments like the iOS app's -SillLayout harness. Each does
/// nothing unless it is passed, so they stay in release builds, where the tests run.
///
///     --synthetic                              the Desktop is a test pattern and nothing is
///                                              advertised, as with the CLI (test clients connect
///                                              to the port in the "Status: Test Pattern Mode" line)
///     -SillLogFile <path>                      log file instead of ~/Library/Logs/Sill/Sill.log
///     -SillSetAfter '<s> key=value[,key=value][; <s> …]'
///                                              change settings s seconds after launch, exactly as
///                                              a control would (maxFPS, quality, resolution (as the
///                                              menu sets them), captureScale, bitrate,
///                                              awayBitrate, awayCaptureScale (a separate away
///                                              value; none: as Quality and Resolution),
///                                              prioritizeSpeed, virtualDisplay,
///                                              sendAudio, remoteAccess, remotePort,
///                                              shareClipboard, shareClipboardImages, offConsoleView, lockAfterSession,
///                                              lockSleepsDisplay, lockOnlyAfterAway, lockWait=5|30,
///                                              darkenScreen=off|away|any, darkenKeysLock,
///                                              darkenHidesPointer, darkenWait=5|30,
///                                              darkenCoversDrops, darkenVoiceOverLocks,
///                                              lockNotAfterUnlockHere, darkenSilencesSpeakers (the bare
///                                              binary only ever says what it would darken),
///                                              headlessDisplay, virtualDesktop,
///                                              virtualDesktopSize=device|main|WxH@S, virtualDesktopHz=0|30|60|120,
///                                              virtualDesktopApps, virtualDesktopWait=5|30,
///                                              showPairingWindowToScreenSharing=0|1).
///     -SillPairAfter <s>                       open a pairing window (Pair a Device…) s
///                                              seconds after launch. With --synthetic and
///                                              SILL_TEST_REMOTE_DIR the link and the code are
///                                              also left there as pairing.url and pairing.code
///                                              (0600), never printed (the log copies stdout)
///     -SillCancelPairingAfter '<s>[; <s> …]'   close the pairing window as its Cancel does (a
///                                              window a device opened quiets its asker), s
///                                              seconds after launch
///     -SillUnpairAfter <s>                     remove every paired device s seconds after launch
///     -SillCableNoticeAfter <s>                show the notice for a device paired over the USB
///                                              cable (a sample one) s seconds after launch
///     -SillMenuAfter '<s>[; <s> …]'            print the status menu as menu.txt shows it, one
///                                              "SillMenuAfter <s> s: " line per line, s seconds
///                                              after launch (the "‹device› Wants to Pair",
///                                              older-device and "Fix the Connection…" items);
///                                              the macOS firewall is asked again first, as the
///                                              menu does when it opens, its answer shown by the
///                                              next print
///     -SillQuitAfter <s>                       Quit (NSApp.terminate) s seconds after launch
///     -SillPrintMenuAfter <s>                  print the status menu as it would open (as menu.txt
///                                              draws it, "menu: " before each line) and Settings ›
///                                              Devices' firewall line, s seconds after
///                                              launch
///     -SillSettingsAfter '<s> <tab>[; <s> <tab> …]'
///                                              open Settings on that tab s seconds after launch,
///                                              as the menu does, and 0.6 s later print the window's
///                                              frame, its pane's whole height and how much shows,
///                                              the visible frame it fits and the cap (issue #59).
///                                              A tab by its name or the start of one (gen,
///                                              devices, streaming, privacy); close closes the window; report
///                                              prints it as it stands; end scrolls the pane to its
///                                              last row; height=<points> sets
///                                              -SillTestScreenHeight (0: the screen's own) and
///                                              posts the screens' change, as the Dock or a
///                                              display would
///     -SillTestScreenHeight <points>           the Settings window fits the top <points> of its
///                                              screen's visible frame, as if the screen were that
///                                              short with the Dock at its bottom
///     -SillSettingsShot <dir>                  each -SillSettingsAfter step also writes the window
///                                              (title bar, toolbar, pane) to <dir>/settings-<s>s-<tab>.png
///     -SillRenderPreviews <dir>                write the four Settings panes (Devices, Streaming and
///                                              Privacy in each of their states), the welcome and
///                                              the pairing window's states, the cable notice, the
///                                              glyphs (each at 1x and 2x too) and menu.txt, the menu
///                                              in each state, to <dir>, then exit. No Screen
///                                              Recording needed: views render offscreen; no identity
///                                              is loaded, no listener opens, and the settings are
///                                              fresh ones kept in memory (`previewModel`)
///
/// These are the bare SillMenuBar binary's (defaults domain "SillMenuBar"; delete it after). Sill.app
/// itself (`AppModel.bundled`: Sill's own code wherever it runs from, AppIdentity) ignores every
/// `-Sill…After` hook, each with one line (docs/home-pairing-plan.md §6.6):
/// they open, answer or remove pairings, or change what the doors admit, and any process of this
/// user can start Sill.app, or a copy of it, with arguments, which then runs with Sill's Screen
/// Recording and Accessibility grants. `-SillTestScreenHeight` and
/// `-SillSettingsShot` go with `-SillSettingsAfter` and are ignored the same way: Sill.app has no
/// use for them. Only local log, synthetic mode and preview options remain.
///
/// The bare binary (and any --synthetic run) never touches the login keychain: its identity lives
/// in SILL_TEST_REMOTE_DIR or in memory (AppModel.makeRemoteAccess).
///
/// The timers are run-loop Timers, never Tasks: NSApp.terminate may run a modal loop, which from
/// a Task would stall the main queue (see AppDelegate).
@MainActor
enum DebugHooks {
    /// Where the log file goes. Read before the app starts (main.swift).
    nonisolated static var logFileURL: URL {
        if let path = UserDefaults.standard.string(forKey: "SillLogFile"), !path.isEmpty {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        }
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")
        return library.appendingPathComponent("Logs/Ship/Ship.log")
    }

    /// The timed hooks, which Sill.app itself ignores.
    static let timedHooks = ["SillSetAfter", "SillPairAfter", "SillCancelPairingAfter", "SillUnpairAfter",
                             "SillCableNoticeAfter", "SillMenuAfter", "SillPrintMenuAfter", "SillSettingsAfter", "SillQuitAfter"]
    /// The Settings window's test arguments (issue #59), which Sill.app itself ignores too.
    static let windowHooks = ["SillTestScreenHeight", "SillSettingsShot"]

    /// TEST ONLY (-SillTestScreenHeight <points>, and -SillSettingsAfter's height=): the Settings
    /// window fits the top <points> of its screen's visible frame (SettingsWindowFit.visible). Nil in
    /// Sill.app itself, and without it.
    static var testScreenHeight: CGFloat? = {
        guard !AppModel.bundled else { return nil }
        let h = UserDefaults.standard.double(forKey: "SillTestScreenHeight")
        return h > 0 ? CGFloat(h) : nil
    }()

    /// The timed hooks, counted from now (launch). In Sill.app, one line for each that was given.
    static func schedule(model: AppModel) {
        let defaults = UserDefaults.standard
        if AppModel.bundled {
            for name in timedHooks + windowHooks where defaults.object(forKey: name) != nil {
                print("-\(name) ignored: Ship.app itself takes no test hook (use the bare SillMenuBar binary).")
            }
            return
        }
        if let spec = defaults.string(forKey: "SillSetAfter") {
            for step in spec.split(separator: ";") {
                let parts = step.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 1)
                guard parts.count == 2, let delay = Double(parts[0]) else {
                    print("SillSetAfter: can’t read “\(step)”; expected '<seconds> key=value[,key=value]'")
                    continue
                }
                let changes = parts[1].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                after(delay) {
                    var config = model.settings.config
                    var pairingSharing: Bool?
                    for change in changes {
                        apply(change, to: &config,
                              pairingSharing: &pairingSharing)
                    }
                    print("SillSetAfter \(parts[0]) s: \(changes.joined(separator: ", "))")
                    model.settings.config = config    // one assignment: several keys, one apply
                    if let pairingSharing { model.settings.showPairingWindowToScreenSharing = pairingSharing }
                }
            }
        }
        let pairAfter = defaults.double(forKey: "SillPairAfter")
        if pairAfter > 0 {
            after(pairAfter) {
                print("SillPairAfter \(pairAfter) s: opening a pairing window")
                model.pairDevice()
            }
        }
        for delay in times(defaults.string(forKey: "SillCancelPairingAfter")) {
            after(delay) {
                let wasShown = model.closePairingWindow?() ?? false
                if !wasShown { model.cancelPairing() }
                print("SillCancelPairingAfter \(delay) s: \(wasShown ? "closed the pairing window" : "no pairing window on screen; cancelled")")
            }
        }
        let unpairAfter = defaults.double(forKey: "SillUnpairAfter")
        if unpairAfter > 0 {
            after(unpairAfter) {
                let ids = model.coordinator?.status.snapshot.remote?.paired.map(\.id) ?? []
                print("SillUnpairAfter \(unpairAfter) s: removing \(ids.count) paired device\(ids.count == 1 ? "" : "s")")
                for id in ids { model.removeDevice(id) }
            }
        }
        let noticeAfter = defaults.double(forKey: "SillCableNoticeAfter")
        if noticeAfter > 0 {
            after(noticeAfter) {
                print("SillCableNoticeAfter \(noticeAfter) s: showing the cable notice for a sample device")
                model.showCableNotice?(CableNotice(name: "iPad (iPad14,1)", fingerprint: "sample"))
            }
        }
        for delay in times(defaults.string(forKey: "SillMenuAfter")) {
            after(delay) {
                model.permissions.refresh()
                model.coordinator?.checkFirewall()   // as the menu does when it opens; the answer shows at the next
                for line in MenuBuilder.dump(MenuBuilder.entries(for: model)).split(separator: "\n") {
                    print("SillMenuAfter \(delay) s: \(line)")
                }
            }
        }
        let printAfter = defaults.double(forKey: "SillPrintMenuAfter")
        if printAfter > 0 {
            after(printAfter) {
                model.permissions.refresh()
                model.loginItem.refresh()
                model.coordinator?.checkFirewall()   // as the menu does when it opens
                print("SillPrintMenuAfter \(printAfter) s:")
                let text = MenuBuilder.dump(MenuBuilder.entries(for: model))
                for line in text.split(separator: "\n", omittingEmptySubsequences: false) where !line.isEmpty { print("menu: \(line)") }
                // The macOS firewall's line as the pane shows it (FirewallRule), with its command.
                let firewall = model.coordinator?.status.snapshot.firewall
                if let firewall, let line = FirewallRule.Copy.paneLine(firewall) {
                    print("Settings › Devices' firewall line: \(line)\(FirewallRule.Copy.command(firewall).map { " \($0)" } ?? "")")
                } else {
                    print("Settings › Devices' firewall line: none (\(firewall.map { String(describing: $0) } ?? "not asked yet"))")
                }
            }
        }
        let shots = defaults.string(forKey: "SillSettingsShot").flatMap { $0.isEmpty ? nil : $0 }
            .map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true) }
        if let shots { try? FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true) }
        for (label, delay, step) in settingsSteps(defaults.string(forKey: "SillSettingsAfter")) {
            after(delay) {
                // Once the layout pass has sized the window.
                @MainActor func report(_ name: String) {
                    after(0.6) {
                        let controller = model.settingsWindowForTests?()
                        print("SillSettingsAfter \(label) s: \(controller?.fitReport() ?? "no Settings window")")
                        if let shots, let controller {
                            let url = shots.appendingPathComponent("settings-\(label)s-\(name).png")
                            print("SillSettingsAfter \(label) s: \(controller.writeShot(to: url) ? "wrote" : "couldn’t write") \(url.path)")
                        }
                    }
                }
                switch step {
                case .close:
                    model.settingsWindowForTests?()?.close()
                    print("SillSettingsAfter \(label) s: closed Settings")
                case .tab(let tab):
                    model.showSettings?(tab)
                    report(tab.rawValue)
                case .report:
                    report("report")
                case .end:
                    let scrolled = model.settingsWindowForTests?()?.scrollPaneToEnd() ?? false
                    print("SillSettingsAfter \(label) s: \(scrolled ? "scrolled the pane to its end" : "no pane to scroll")")
                    report("end")
                case .height(let h):
                    testScreenHeight = h > 0 ? h : nil
                    print("SillSettingsAfter \(label) s: the test screen height is \(h > 0 ? "\(Int(h)) pt" : "the screen's own") now; posting the screens' change")
                    NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
                    report("height\(Int(h))")
                }
            }
        }
        let quitAfter = defaults.double(forKey: "SillQuitAfter")
        if quitAfter > 0 {
            after(quitAfter) {
                print("SillQuitAfter \(quitAfter) s: quitting")
                NSApp.terminate(nil)
            }
        }
    }

    /// A run-loop Timer `delay` seconds from now (the modal-loop rule: never a Task).
    private static func after(_ delay: Double, _ body: @escaping @MainActor () -> Void) {
        let timer = Timer(timeInterval: delay, repeats: false) { _ in
            MainActor.assumeIsolated { body() }
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    private enum SettingsStep { case tab(SettingsTab), close, report, end, height(CGFloat) }

    /// "2 remote; 4 report; 6 height=700; 8 close" (-SillSettingsAfter): each step's seconds as
    /// written, as a number, and what it does. A tab by its raw value or title, or the start of one,
    /// without spaces and in any case; a bad step is skipped with a line.
    private static func settingsSteps(_ spec: String?) -> [(String, Double, SettingsStep)] {
        guard let spec else { return [] }
        return spec.split(separator: ";").compactMap { raw in
            let parts = raw.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 1).map(String.init)
            guard parts.count == 2, let delay = Double(parts[0]), delay > 0 else {
                print("SillSettingsAfter: can’t read “\(raw)”; expected '<seconds> <tab or step>'")
                return nil
            }
            let word = parts[1].lowercased().replacingOccurrences(of: " ", with: "")
            if word == "close" { return (parts[0], delay, .close) }
            if word == "report" { return (parts[0], delay, .report) }
            if word == "end" { return (parts[0], delay, .end) }
            if word.hasPrefix("height=") {
                guard let h = Double(word.dropFirst("height=".count)), h >= 0 else {
                    print("SillSettingsAfter: can’t read “\(parts[1])”; expected height=<points>")
                    return nil
                }
                return (parts[0], delay, .height(CGFloat(h)))
            }
            let matches = SettingsTab.allCases.filter {
                $0.rawValue.lowercased().hasPrefix(word) || $0.title.lowercased().replacingOccurrences(of: " ", with: "").hasPrefix(word)
            }
            guard matches.count == 1, let tab = matches.first else {
                print("SillSettingsAfter: “\(parts[1])” is no step: a tab (general, devices, streaming, privacy, or the start of one), close, report, end or height=<points>")
                return nil
            }
            return (parts[0], delay, .tab(tab))
        }
    }

    /// "3; 9.5; 15" (or "3, 9.5"): the times a hook fires; a bad entry is skipped with a line.
    private static func times(_ spec: String?) -> [Double] {
        guard let spec else { return [] }
        return spec.split(whereSeparator: { $0 == ";" || $0 == "," }).compactMap { part in
            let text = part.trimmingCharacters(in: .whitespaces)
            guard let t = Double(text), t > 0 else { print("Debug hook: can’t read “\(text)” as seconds"); return nil }
            return t
        }
    }

    private static func apply(_ change: String, to config: inout HostConfig,
                              pairingSharing: inout Bool?) {
        let kv = change.split(separator: "=", maxSplits: 1).map(String.init)
        guard kv.count == 2 else { print("SillSetAfter: can’t read “\(change)”"); return }
        let (key, value) = (kv[0], kv[1])
        let flag = ["1", "true", "yes", "on"].contains(value.lowercased())
        switch key {
        case "maxFPS": if let v = Int(value) { config.maxFPS = v }
        case "captureScale": if let v = Double(value) { config.captureScale = CGFloat(v) }
        case "bitrate": if let v = Int(value) { config.bitrate = v }
        // A separate away value, or "none" for the one Quality and Resolution again.
        case "awayBitrate": if value == "none" { config.awayBitrate = nil } else if let v = Int(value) { config.awayBitrate = v }
        case "awayCaptureScale": if value == "none" { config.awayCaptureScale = nil } else if let v = Double(value) { config.awayCaptureScale = CGFloat(v) }
        case "quality": if let v = Int(value) { config.quality = v }
        case "resolution": if let v = Double(value) { config.resolution = CGFloat(v) }
        case "prioritizeSpeed": config.prioritizeSpeed = flag
        case "virtualDisplay": config.virtualDisplay = flag
        case "sendAudio": config.sendAudio = flag
        case "remoteAccess": config.remoteAccess = flag
        case "remotePort": if let v = Int(value) { config.remotePort = v }
        case "shareClipboard": config.shareClipboard = flag
        case "shareClipboardImages": config.shareClipboardImages = flag
        case "offConsoleView": config.offConsoleView = flag
        case "lockAfterSession": config.lockAfterSession = flag
        case "lockSleepsDisplay": config.lockSleepsDisplay = flag
        case "lockOnlyAfterAway": config.lockOnlyAfterAway = flag
        case "lockWait":
            if let wait = Int(value).flatMap(HostConfig.LockWait.init(rawValue:)) { config.lockWait = wait } else { print("SillSetAfter: lockWait=5 or 30") }
        case "darkenScreen":
            if let scope = HostConfig.Darken(rawValue: value) { config.darkenScreen = scope } else { print("SillSetAfter: darkenScreen=off, away or any") }
        case "darkenKeysLock": config.darkenKeysLock = flag
        case "headlessDisplay": config.headlessDisplay = flag
        case "virtualDesktop": config.virtualDesktop = flag
        case "virtualDesktopSize": config.virtualDesktopSize = value
        case "virtualDesktopHz": if let v = Int(value) { config.virtualDesktopHz = v }
        case "darkenHidesPointer": config.darkenHidesPointer = flag
        case "darkenCoversDrops": config.darkenCoversDrops = flag
        case "darkenVoiceOverLocks": config.darkenVoiceOverLocks = flag
        case "darkenSilencesSpeakers": config.darkenSilencesSpeakers = flag
        case "lockNotAfterUnlockHere": config.lockNotAfterUnlockHere = flag
        case "darkenWait":
            if let wait = Int(value).flatMap(HostConfig.DarkenWait.init(rawValue:)) { config.darkenWait = wait } else { print("SillSetAfter: darkenWait=5 or 30") }
        case "virtualDesktopApps": config.virtualDesktopApps = flag
        case "shareFiles": config.shareFiles = flag
        case "deviceMicrophone": config.deviceMicrophone = flag
        case "deviceCamera": config.deviceCamera = flag
        case "virtualDesktopWait":
            if let wait = Int(value).flatMap(HostConfig.VirtualDesktopWait.init(rawValue:)) { config.virtualDesktopWait = wait } else { print("SillSetAfter: virtualDesktopWait=5 or 30") }
        case "showPairingWindowToScreenSharing": pairingSharing = flag
        default: print("SillSetAfter: no setting called \(key)")
        }
    }

    // MARK: Previews

    /// The previews were asked for: nothing else starts, and nothing saved is read or written.
    static var rendersPreviews: Bool { UserDefaults.standard.string(forKey: "SillRenderPreviews").map { !$0.isEmpty } ?? false }

    /// A fresh Mac's model, its settings in memory alone: a preview must neither show what this Mac's own app saved nor
    /// leave a key behind.
    static func previewModel() -> AppModel { AppModel(settings: HostSettings(defaults: MemoryDefaults())) }

    /// -SillRenderPreviews <dir>: renders and exits. Called before anything else starts.
    static func renderPreviewsIfAsked(model: AppModel) {
        guard let dir = UserDefaults.standard.string(forKey: "SillRenderPreviews"), !dir.isEmpty else { return }
        let out = URL(fileURLWithPath: (dir as NSString).expandingTildeInPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        func shot<V: View>(_ view: V, _ name: String) {
            for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                // A view with no window reads a display scale of 1 while the bitmap is 2×: the QR code
                // would be made for 1× and smoothed on the way up. A Retina window gets 2 by itself.
                render(view.environment(\.displayScale, 2).background(Color(nsColor: .windowBackgroundColor)),
                       appearance: appearance, to: out.appendingPathComponent("\(name)-\(look).png"))
            }
        }
        func form<V: View>(@ViewBuilder _ content: () -> V) -> some View {
            Form(content: content).formStyle(.grouped).frame(width: 520)
        }

        shot(SettingsPane(tab: .general, model: model, previewClipboardAccess: .allowed), "pane-general")
        shot(SettingsPane(tab: .streaming, model: model, previewStatus: HostStatusSnapshot()), "pane-streaming")
        // Streaming while Sill's own display shows on a Mac with no working screen (PR #200), while the guard for #380
        // holds, and on a connection that cannot carry the quality.
        for (state, status) in noScreenPaneSamples() + [("link-behind", linkSamples()[0].snapshot)] {
            shot(SettingsPane(tab: .streaming, model: model, previewStatus: status), "pane-streaming-\(state)")
        }
        // Its Virtual Desktop section in each of its states (phase 2b).
        for sample in virtualDesktopSamples() {
            shot(form {
                VirtualDesktopSection(on: .constant(sample.on), apps: .constant(sample.apps), wait: .constant(sample.wait),
                                      size: .constant(sample.size), hz: .constant(sample.hz), snapshot: sample.status, accessibility: sample.accessibility,
                                      tryAgain: nil, known: sample.known, draft: sample.draft)
            }, "pane-virtualDesktop-\(sample.name)")
        }
        for sample in devicesPaneSamples() {
            let reach = StatusText.reach(sample.snapshot, hasCoordinator: true)
            shot(DevicesPane(reach: reach, paired: sample.snapshot.remote?.paired ?? [], connected: sample.connected,
                             address: sample.snapshot.remote?.addresses.first?.host, firewall: sample.snapshot.firewall,
                             canPair: StatusText.canPair(sample.snapshot, reach), macName: "MacBook Pro", remoteAccess: .constant(sample.snapshot.remote?.remoteAccess ?? true), port: 7455,
                             actions: DevicesPane.Actions(), now: previewNow, showsMore: sample.showsMore)
                .formStyle(.grouped).frame(width: 520), "pane-devices-\(sample.name)")
        }
        // The firewall's line alone in each verdict that shows one (FirewallRule).
        for (name, verdict) in firewallSamples { shot(form { FirewallSection(verdict: verdict) }, "pane-firewall-\(name)") }
        for sample in privacyPaneSamples() {
            shot(PrivacyPane(config: .constant(sample.config), darkenScreen: .constant(sample.config.darkenScreen != .off),
                             darkenOnlyAway: .constant(sample.config.darkenScreen != .any),
                             showPairingWindowToScreenSharing: .constant(false), systemAudio: sample.systemAudio,
                             privacyLock: sample.privacyLock, accessibility: sample.permissions.accessibility) {
                Section("What Ship can do") {
                    PermissionRow(title: "Screen Recording", allowed: sample.permissions.screenRecording,
                                  explanation: PermissionWords.screenRecording, button: "Allow…") {}
                    PermissionRow(title: "Accessibility", allowed: sample.permissions.accessibility,
                                  explanation: PermissionWords.accessibility, button: "Allow…") {}
                }
            }
            .formStyle(.grouped).frame(width: 520), "pane-privacy-\(sample.name)")
        }
        // System Audio Recording's and Removable Volumes' rows in each state they show (AGENT-RULES rule 16).
        for (state, access) in [("allowed", DarkenPolicy.Speakers.Access.allowed), ("notasked", .notAsked), ("denied", .denied),
                                ("unknown", .unknown)] {
            shot(form {
                PermissionRow(title: DarkenPolicy.Speakers.rowTitle, allowed: DarkenPolicy.Speakers.rowAllowed(access),
                              explanation: DarkenPolicy.Speakers.rowExplanation, button: DarkenPolicy.Speakers.rowButton(access)) {}
            }, "pane-permissions-audio-\(state)")
        }
        for (state, access) in [("allowed", RemovableVolumesPermission.Access.allowed), ("notasked", .notAsked),
                                ("denied", .denied), ("unknown", .unknown)] {
            shot(form { RemovableVolumesRow(access: access) {} }, "pane-permissions-volumes-\(state)")
        }
        // What a person at a dark Mac sees on each display (DarkenPolicy's hint, PrivacyCurtain.swift's view at a
        // 1512×982 pt screen's size), drawn offscreen like every preview here: never a window.
        for (hintName, hint) in [("lock", DarkenPolicy.Hint.lock), ("pass", DarkenPolicy.Hint.pass), ("left", DarkenPolicy.Hint.left(5))] {
            let view = CurtainView.preview(size: NSSize(width: 1512, height: 982), hint: hint)
            if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("privacy-hint-\(hintName).png"))
            }
        }
        // General's clipboard section in each of macOS's answers (ClipboardPolicy.MacAccess), and with
        // the switch off, when it says nothing of them; Include images on under it, and off
        // ("images-off"), and dimmed with the switch off.
        let clipboardSamples: [(String, Bool, Bool, ClipboardPolicy.MacAccess)] = [
            ("allowed", true, true, .allowed), ("notasked", true, true, .notAsked), ("asks", true, true, .asks),
            ("denied", true, true, .denied), ("off-denied", false, true, .denied), ("images-off", true, false, .allowed),
        ]
        for (name, on, images, access) in clipboardSamples {
            shot(form { ClipboardSection(shareClipboard: .constant(on), images: .constant(images), access: access) }, "pane-clipboard-\(name)")
        }
        // Files from devices (docs/files-plan.md §9): the switch on and off, the default folder and another, and a folder
        // on another disk while Removable Volumes is refused.
        let filesSamples: [(String, Bool, String?, RemovableVolumesPermission.Access)] = [
            ("on", true, nil, .allowed), ("off", false, nil, .allowed), ("folder", true, "/Volumes/Stick/From iPad", .allowed),
            ("folder-refused", true, "/Volumes/Stick/From iPad", .denied),
        ]
        for (name, on, folder, access) in filesSamples {
            shot(form { FilesSection(shareFiles: .constant(on), folderPath: .constant(folder), removableVolumes: access) }, "pane-files-\(name)")
        }
        // Ship Microphone: its section off, and on in each state, one installing and one failed; its row in Privacy.
        var micSamples: [(String, Bool, MicrophoneSetup.State, MicrophoneSetup.Action?, String?)] = [("off", false, .missing, nil, nil),
                                                                                                    ("off-installed", false, .setUp, nil, nil)]
        for state in MicrophoneSetup.State.allCases { micSamples.append((state.rawValue, true, state, nil, nil)) }
        micSamples.append(("installing", true, .missing, .install, nil))
        micSamples.append(("failed", true, .missing, nil, MicrophoneSetup.Copy.failed(.install, detail: "The copy’s signature didn’t check out.")))
        for (name, on, state, busy, failure) in micSamples {
            shot(form { MicrophoneSection(on: .constant(on), state: state, busy: busy, failure: failure) }, "pane-microphone-\(name)")
        }
        for state in MicrophoneSetup.State.allCases where state != .unavailable {
            shot(form { MicrophoneRow(state: state) {} }, "pane-permissions-microphone-\(state.rawValue)")
        }
        // Ship Camera, the same.
        var cameraSamples: [(String, Bool, CameraSetup.State, CameraSetup.Action?, String?)] = [("off", false, .missing, nil, nil), ("off-installed", false, .setUp, nil, nil)]
        for state in CameraSetup.State.allCases { cameraSamples.append((state.rawValue, true, state, nil, nil)) }
        cameraSamples.append(("installing", true, .missing, .install, nil))
        cameraSamples.append(("failed", true, .missing, nil, CameraSetup.Copy.failed(.install, detail: "The operation couldn’t be completed.")))
        for (name, on, state, busy, failure) in cameraSamples {
            shot(form { CameraSection(on: .constant(on), state: state, busy: busy, failure: failure) }, "pane-camera-\(name)")
        }
        for state in CameraSetup.State.allCases where state != .unavailable { shot(form { CameraRow(state: state) {} }, "pane-permissions-camera-\(state.rawValue)") }
        for sample in pairingSamples() {
            shot(PairDeviceView(offer: sample.offer, status: sample.status, remoteAccess: sample.remoteAccess,
                                actions: PairDeviceView.Actions(), now: previewNow), "pairing-\(sample.name)")
        }
        shot(CableNoticeView(name: "iPad (iPad14,1)", actions: CableNoticeView.Actions(), still: true), "pairing-cablenotice")
        // The welcome window: nothing allowed yet and no Tailscale; Screen Recording asked for and waiting for a new
        // launch; ready to pair; and a Mac that is all set, opened again from Settings.
        let ready = MacReach.ready(address: "100.101.102.103")
        shot(WelcomeView(screenRecording: false, accessibility: false, reach: .noTailscale, canPair: false, paired: false,
                         actions: WelcomeView.Actions()), "welcome-new")
        shot(WelcomeView(screenRecording: false, accessibility: true, askedScreenRecording: true, relaunch: true, reach: ready,
                         canPair: true, paired: false, actions: WelcomeView.Actions()), "welcome-relaunch")
        shot(WelcomeView(screenRecording: true, accessibility: true, reach: ready, canPair: true, paired: false,
                         actions: WelcomeView.Actions()), "welcome-ready")
        shot(WelcomeView(screenRecording: true, accessibility: true, reach: ready, canPair: true, paired: true,
                         actions: WelcomeView.Actions()), "welcome-paired")

        var menuText = ""
        for sample in samples() + linkSamples() {
            let p = StatusText.present(snapshot: sample.snapshot, permissions: sample.permissions,
                                       startupError: sample.startupError, hasCoordinator: sample.startupError == nil, now: previewNow)
            var config = HostConfig.app
            if sample.name == "separate-away" { config.awayBitrate = 4_000_000; config.awayCaptureScale = 1 }
            menuText += "=== \(sample.name) (glyph: \(p.glyph), tooltip: \(p.tooltip))\n"
            menuText += MenuBuilder.dump(MenuBuilder.entries(presentation: p, config: config)) + "\n"
        }
        try? menuText.write(to: out.appendingPathComponent("menu.txt"), atomically: true, encoding: .utf8)
        renderGlyphs(to: out)
        print("Previews written to \(out.path)")
        exit(0)
    }

    private static func render<V: View>(_ view: V, appearance: NSAppearance.Name, to url: URL) {
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: appearance)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        host.layoutSubtreeIfNeeded()
        guard host.bounds.width > 0, host.bounds.height > 0,
              let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            print("Preview \(url.lastPathComponent): nothing to render")
            return
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    /// Every glyph state as the menu bar draws it, black on light and white on dark, at 1x and at 2x
    /// (glyph-<state>-<scale>x-<look>.png, their own pixels), and all of them side by side, each pixel eight times as
    /// large, 1x over 2x (glyphs.png): what a person would check against the screen.
    private static func renderGlyphs(to out: URL) {
        func bitmap(_ width: Int, _ height: Int, points: NSSize, _ draw: () -> Void) -> NSBitmapImageRep? {
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                             samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                             bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
            rep.size = points
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            draw()
            NSGraphicsContext.restoreGraphicsState()
            return rep
        }
        let side = StatusGlyph.size.width, bar: CGFloat = 24, zoom: CGFloat = 8
        func menuBar(_ state: GlyphState, scale: Int, dark: Bool) -> NSBitmapImageRep? {
            // The glyph tinted on a layer of its own first, as the menu bar does with a template.
            guard let tinted = bitmap(Int(side) * scale, Int(side) * scale, points: StatusGlyph.size, {
                let all = NSRect(origin: .zero, size: StatusGlyph.size)
                StatusGlyph.image(state).draw(in: all)
                (dark ? NSColor.white : .black).set()
                all.fill(using: .sourceAtop)
            }) else { return nil }
            return bitmap(Int(bar) * scale, Int(bar) * scale, points: NSSize(width: bar, height: bar)) {
                NSColor(white: dark ? 0.16 : 0.92, alpha: 1).setFill()
                NSRect(x: 0, y: 0, width: bar, height: bar).fill()
                tinted.draw(in: NSRect(x: (bar - side) / 2, y: (bar - side) / 2, width: side, height: side), from: .zero,
                            operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
        }
        let states = GlyphState.allCases
        let cell = bar * zoom + 12
        let sheet = NSSize(width: cell * CGFloat(states.count) + 12, height: cell * 4 + 12)
        let rep = bitmap(Int(sheet.width), Int(sheet.height), points: sheet) {
            NSColor.white.setFill()
            NSRect(origin: .zero, size: sheet).fill()
            NSGraphicsContext.current?.imageInterpolation = .none
            for (row, look) in [(1, false), (2, false), (1, true), (2, true)].enumerated() {
                for (i, state) in states.enumerated() {
                    guard let glyph = menuBar(state, scale: look.0, dark: look.1) else { continue }
                    try? glyph.representation(using: .png, properties: [:])?
                        .write(to: out.appendingPathComponent("glyph-\(state.rawValue)-\(look.0)x-\(look.1 ? "dark" : "light").png"))
                    glyph.draw(in: NSRect(x: 12 + CGFloat(i) * cell, y: sheet.height - CGFloat(row + 1) * cell, width: bar * zoom, height: bar * zoom),
                               from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                               hints: [.interpolation: NSImageInterpolation.none.rawValue])
                }
            }
        }
        try? rep?.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("glyphs.png"))
    }

    // MARK: Canned states

    /// Stand-ins for connections: a device's id is its connection's ObjectIdentifier.
    private static let tokens = [NSObject(), NSObject()]

    private struct Sample {
        var name: String
        var snapshot: HostStatusSnapshot
        var permissions = PermissionState(screenRecording: true, accessibility: true)
        var startupError: String?
    }

    private static func samples() -> [Sample] {
        var list = localSamples()
        // Reachable through Tailscale, with an iPhone and an iPad paired, unless a sample says otherwise.
        for i in list.indices where list[i].snapshot.remote == nil { list[i].snapshot.remote = reachable(paired: [pairedIPhone, pairedIPad]) }
        func with(_ name: String, _ change: (inout RemoteStatus) -> Void) {
            var snapshot = HostStatusSnapshot()
            var r = reachable(paired: [pairedIPhone])
            change(&r)
            snapshot.remote = r
            list.append(Sample(name: name, snapshot: snapshot))
        }
        with("ready-iphone") { _ in }
        with("ready-nothing-paired") { $0.paired = [] }
        with("off") { $0.remoteAccess = false; $0.listener = .off }
        with("no-tailscale") { $0.addresses = [] }
        with("port-in-use") { $0.listener = .portInUse(7455) }
        with("separate-away") { _ in }
        // A device's ask while its window shows the code, while the limits kept one from opening, and while this Mac was
        // locked; an older device refused; the keychain unusable.
        let asked = previewNow.addingTimeInterval(-20)
        with("wants-to-pair") {
            $0.pairingRequest = RemoteStatus.PairingRequest(name: "iPad (iPad14,1)", at: asked, reason: "showing")
            $0.pairing = .open(requestedBy: "iPad (iPad14,1)", expiresAt: previewNow.addingTimeInterval(280), triesLeft: 5,
                               lastWrongFrom: nil, byDevice: true)
        }
        with("wants-to-pair-limit") { $0.pairingRequest = RemoteStatus.PairingRequest(name: "iPhone (iPhone17,1)", at: asked, reason: "limit") }
        with("wants-to-pair-locked") { $0.pairingRequest = RemoteStatus.PairingRequest(name: "iPad (iPad14,1)", at: asked, reason: "locked") }
        with("older-device") { $0.olderDeviceAt = previewNow.addingTimeInterval(-90) }
        with("no-key") { $0.identityProblem = keychainProblem }
        for (name, verdict) in [("firewall-blocked", firewallSamples[0].verdict), ("firewall-blocks-all", firewallSamples[3].verdict)] {
            with(name) { _ in }
            list[list.count - 1].snapshot.firewall = verdict
        }
        return list
    }

    static let pairedIPhone = PairedDeviceSummary(id: "iphone", keyPrefix: "9XQ3M1", name: "Studio iPhone", model: "iPhone17,1",
                                                  pairedAt: previewNow.addingTimeInterval(-30 * 86_400), method: PairRequest.qr,
                                                  lastSeen: previewNow.addingTimeInterval(-120), lastRoute: "through Tailscale")
    static let pairedIPad = PairedDeviceSummary(id: "ipad", keyPrefix: "5KD2Q7", name: "iPad (iPad14,1)", model: "iPad14,1",
                                                pairedAt: previewNow.addingTimeInterval(-12 * 86_400), method: PairRequest.code,
                                                lastSeen: previewNow.addingTimeInterval(-3 * 86_400), lastRoute: "through Tailscale")

    /// Remote Access on and listening, this Mac on Tailscale.
    static func reachable(paired: [PairedDeviceSummary]) -> RemoteStatus {
        RemoteStatus(remoteAccess: true, listener: .listening(7455),
                     addresses: [MacAddress(host: "100.101.102.103", kind: MacAddress.vpn, via: "Tailscale")], paired: paired,
                     homeDoor: .pairingRequired)
    }

    /// The macOS firewall's verdicts that Settings › Devices shows a line for (pane-firewall-<name>),
    /// each FirewallRule's own verdict on the answers SILL_TEST_FIREWALL's word gives (as macOS 27
    /// prints them) for Sill.app in Applications: the report's Mac first (its executable blocked), its
    /// bundle, both, every incoming connection, and a copy whose path a shell needs quoted.
    static let firewallSamples: [(name: String, verdict: FirewallRule.Verdict)] = {
        let installed = FirewallRule.paths(executable: "/Applications/Ship.app/Contents/MacOS/Ship")
        let spaced = FirewallRule.paths(executable: "/Applications/Ship Beta.app/Contents/MacOS/Ship")
        func judged(_ word: String, _ paths: FirewallRule.Paths) -> FirewallRule.Verdict {
            FirewallRule.verdict(FirewallRule.testAnswers(.word(word), fileText: nil, paths: paths), paths: paths)
        }
        return [("executable", judged("executable", installed)), ("bundle", judged("bundle", installed)),
                ("both", judged("both", installed)), ("all", judged("all", installed)), ("quoted", judged("executable", spaced))]
    }()

    /// Virtual Display's states for a Mac with no working screen (PR #200): Sill's display sized to an iPad mini with the
    /// Desktop streaming on it, the same kept after the iPad disconnected, and the guard for #380 holding.
    /// The Virtual Desktop's section in Settings › Streaming (phase 2b): off; on and available; on with a size chosen (5K at
    /// Retina, wider than 4096 pixels); on and showing on an iPad mini; made and kept; without Accessibility; where it
    /// cannot be made (Screen Recording); while the guard for #380 holds.
    /// Custom… (part B, 2026-11-25): its fields empty with no device known; a size within the budget for the devices this
    /// Mac knows (an iPad Pro 13-inch as it is, an iPhone 15 Pro scaled); one over the ceiling (its sentence); one in use
    /// that this Mac's encoder takes only scaled (its note); and one an iPad mini gets scaled.
    /// Open apps on the Virtual Desktop (2026-11-29) under the switch: on in each (its default), disabled while it is off;
    /// and off while the Virtual Desktop shows on an iPad mini (`apps-off`).
    /// Keep it after no device shows it (2026-11-29) under them: 5 seconds in each (its default), disabled while it is off;
    /// and 30 seconds while it is made and kept, the footnote and the status saying 30 (`kept-30`).
    static func virtualDesktopSamples() -> [(name: String, on: Bool, apps: Bool, wait: HostConfig.VirtualDesktopWait, size: String, hz: Int,
                                            status: HostStatusSnapshot, accessibility: Bool, known: [VirtualDesktopBudget.Device],
                                            draft: (width: String, height: String, retina: Bool, hz: String)?)] {
        var available = HostStatusSnapshot()
        available.virtualDesktop = HostStatusSnapshot.VirtualDesktop(available: true, note: nil, shown: false)
        var showing = available
        showing.virtualDesktop.shown = true
        showing.sillDisplay = HostStatusSnapshot.SillDisplay(widthPt: 1218, heightPt: 800, scale: 2, hz: 60, device: "iPad mini", virtualDesktop: true)
        showing.stream = HostStatusSnapshot.Stream(kind: .desktop, title: "Whole Desktop", width: 2436, height: 1600, fps: 60,
                                                   mbps: 15, onVirtualDisplay: false, softwareEncoder: false, onSillDisplay: true)
        var kept = showing
        kept.virtualDesktop.shown = false
        kept.stream = nil
        var noRecording = HostStatusSnapshot()
        noRecording.virtualDesktop = HostStatusSnapshot.VirtualDesktop(available: false, note: VirtualDesktopWords.needsScreenRecording, shown: false)
        var held = HostStatusSnapshot()
        held.displayMakeHeld = true
        held.virtualDesktop = HostStatusSnapshot.VirtualDesktop(available: false, note: VirtualDesktopWords.guardHolds, shown: false)
        // Named as a device of Sill's names itself (its kind and model identifier, ClientStatsReporter.deviceName): an iPad Pro
        // 13-inch, an iPhone 15 Pro, an iPad mini.
        let pro13 = VirtualDesktopBudget.Device(name: "iPad (iPad16,6)", pixelWidth: 2064, pixelHeight: 2752, phone: false, fps: 120)
        let iPhone = VirtualDesktopBudget.Device(name: "iPhone (iPhone16,1)", pixelWidth: 1179, pixelHeight: 2556, phone: true, fps: 120)
        let mini = VirtualDesktopBudget.Device(name: "iPad (iPad14,1)", pixelWidth: 1488, pixelHeight: 2266, phone: false, fps: 60)
        var encoderHeld = available
        encoderHeld.virtualDesktop.encoder = VirtualDesktopBudget.Encoder(widest: 4096, fps: 38)
        encoderHeld.virtualDesktop.encoderFor = "7680x4320@1:60"
        return [
            ("off", false, true, .short, "device", 0, available, true, [], nil),
            ("on", true, true, .short, "device", 0, available, true, [], nil),
            ("on-5k", true, true, .short, "2560x1440@2", 60, available, true, [], nil),
            ("showing", true, true, .short, "device", 0, showing, true, [], nil),
            ("apps-off", true, false, .short, "device", 0, showing, true, [], nil),
            ("kept", true, true, .short, "device", 0, kept, true, [], nil),
            ("kept-30", true, true, .long, "device", 0, kept, true, [], nil),
            ("noaccessibility", true, true, .short, "device", 0, available, false, [], nil),
            ("norecording", true, true, .short, "device", 0, noRecording, true, [], nil),
            ("guard", true, true, .short, "device", 0, held, true, [], nil),
            ("custom-empty", true, true, .short, "device", 0, available, true, [], ("", "", true, "")),
            ("custom-within", true, true, .short, "device", 0, available, true, [pro13, iPhone], ("5504", "4128", true, "120")),
            ("custom-over", true, true, .short, "device", 0, available, true, [pro13, iPhone], ("6016", "5000", false, "120")),
            ("custom-encoder", true, true, .short, "7680x4320@1", 60, encoderHeld, true, [pro13], nil),
            ("custom-scaled", true, true, .short, "device", 0, available, true, [pro13, mini, iPhone], ("7680", "2160", false, "120")),
        ]
    }

    static func noScreenPaneSamples() -> [(String, HostStatusSnapshot)] {
        var showing = HostStatusSnapshot()
        showing.virtualDisplayOn = true
        showing.sillDisplay = HostStatusSnapshot.SillDisplay(widthPt: 1218, heightPt: 800, scale: 2, hz: 60, device: "iPad mini")
        showing.stream = HostStatusSnapshot.Stream(kind: .desktop, title: "Whole Desktop", width: 2436, height: 1600, fps: 60,
                                                   mbps: 15, onVirtualDisplay: false, softwareEncoder: false, onSillDisplay: true)
        var kept = showing
        kept.stream = nil
        var held = HostStatusSnapshot()
        held.virtualDisplayOn = true
        held.displayMakeHeld = true
        held.lastStageFailure = "Ship quit twice while making its display"
        return [("noscreen", showing), ("noscreen-kept", kept), ("guard", held)]
    }

    /// One device through Tailscale, streaming.
    private static func samples_remoteBase() -> HostStatusSnapshot {
        var s = localSamples().first { $0.name == "streaming" }?.snapshot ?? HostStatusSnapshot()
        s.devices = [HostStatusSnapshot.Device(id: ObjectIdentifier(tokens[0]), endpoint: "100.84.3.2:61022",
                                               name: "iPad (iPad14,1)", fps: 60, frameAgeMs: 41, rttMs: 48,
                                               remoteRoute: "through Tailscale")]
        s.remote = reachable(paired: [pairedIPad])
        return s
    }

    /// link-behind and link-stalled: the remote device at Pro on a link that cannot carry
    /// it (3 fps, a 531 ms round trip), and on a path gone dead both ways.
    private static func linkSamples() -> [Sample] {
        var behind = samples_remoteBase()
        behind.devices[0].fps = 3
        behind.devices[0].frameAgeMs = 1_840
        behind.devices[0].rttMs = 531
        behind.devices[0].link = HostStatusSnapshot.LinkStatus(state: .behind, withheld: 52, bitrate: 40_000_000, carriedKbps: 6_400,
                                                               suggestedBitrate: 4_000_000, suggestedCaptureScale: 1)
        behind.stream?.mbps = 40
        var stalled = behind
        stalled.devices[0].fps = 0
        stalled.devices[0].rttMs = -1
        stalled.devices[0].link = HostStatusSnapshot.LinkStatus(state: .stalled, withheld: 60, bitrate: 40_000_000)
        return [Sample(name: "link-behind", snapshot: behind), Sample(name: "link-stalled", snapshot: stalled)]
    }

    private static func localSamples() -> [Sample] {
        // Each word once or more: the iPad on Wi-Fi, on the USB cable ("connected" and the software
        // encoder sample), the iPhone over peer-to-peer Wi-Fi (with the iPad, and alone on a still
        // window); the test pattern's loopback client has none.
        let ipad = HostStatusSnapshot.Device(id: ObjectIdentifier(tokens[0]), endpoint: "192.168.1.23:52344",
                                             name: "iPad (iPad14,1)", fps: 118, frameAgeMs: 9, rttMs: 7, route: .wifi)
        var cabledIPad = ipad
        cabledIPad.endpoint = "fe80::1%anri0.61390"
        cabledIPad.route = .wired
        var iphone = HostStatusSnapshot.Device(id: ObjectIdentifier(tokens[1]), endpoint: "fe80::2%awdl0.63101",
                                               name: "iPhone (iPhone17,1)", fps: 60, frameAgeMs: 11, rttMs: 8, route: .direct)
        iphone.pairedName = "Studio iPhone"
        let window = HostStatusSnapshot.Stream(kind: .window, title: "Safari — Apple Developer Documentation: ScreenCaptureKit",
                                               width: 3024, height: 1898, fps: 120, mbps: 30,
                                               onVirtualDisplay: true, softwareEncoder: false)
        var idle = HostStatusSnapshot()
        idle.network = .advertising("Noah’s MacBook Pro")
        var registering = HostStatusSnapshot()
        registering.network = .registering
        var connected = idle
        connected.devices = [cabledIPad]
        var streaming = connected
        streaming.devices = [ipad]
        streaming.stream = window
        streaming.encodedFPS = 118
        streaming.virtualDisplayOn = true
        var two = streaming
        two.devices = [ipad, iphone]
        // The Mac's sound going to the one device (Send Audio on), on the virtual display over Wi-Fi,
        // ending in "sound" (`remote-sound` is the same from away).
        var sound = streaming
        sound.audio = HostStatusSnapshot.Audio(source: "Safari", devices: 1)
        // A still window on the Mac's own screen (virtual display off) to one device, at the most the
        // menu offers (Maximum at 120 fps: 80 Mbps) over the widest word: the source row stays on one
        // line, as it does while the picture changes, so the open menu keeps its height. The device
        // gets no frames, so its row reads "0 fps · frame age –".
        var stillIPhone = iphone
        stillIPhone.fps = 0
        stillIPhone.frameAgeMs = -1
        var still = idle
        still.devices = [stillIPhone]
        still.stream = window
        still.stream?.onVirtualDisplay = false
        still.stream?.mbps = 80
        var software = connected
        software.softwareEncoder = true
        software.stream = HostStatusSnapshot.Stream(kind: .desktop, title: "Whole Desktop", width: 1512, height: 982, fps: 60,
                                                    mbps: 15, onVirtualDisplay: false, softwareEncoder: true)
        software.encodedFPS = 0
        var stuck = software
        stuck.hardwareEncoderStuck = true
        var fallback = streaming
        fallback.stream?.onVirtualDisplay = false
        fallback.lastStageFailure = "needs Accessibility"
        var test = HostStatusSnapshot()
        test.synthetic = true
        test.network = .notAdvertised(port: 56192)
        test.devices = [HostStatusSnapshot.Device(id: ObjectIdentifier(tokens[0]), endpoint: "127.0.0.1:49538")]
        test.stream = HostStatusSnapshot.Stream(kind: .testPattern, title: "Test Pattern", width: 3024, height: 1898, fps: 60,
                                                mbps: 15, onVirtualDisplay: false, softwareEncoder: false)
        test.encodedFPS = 60
        var waiting = HostStatusSnapshot()
        waiting.network = .waiting("POSIXErrorCode(rawValue: 50): Network is down")
        var failed = HostStatusSnapshot()
        failed.network = .failed("POSIXErrorCode(rawValue: 48): Address already in use")
        // The off-console view (docs/off-console-plan.md): another user on the screen, this account shown.
        var offConsoleView = streaming
        offConsoleView.offConsoleView = true
        // A Mac with no working screen (PR #200): the Desktop on Sill's own display, sized to the iPad mini.
        var sillsDisplay = connected
        sillsDisplay.devices = [ipad]
        sillsDisplay.stream = HostStatusSnapshot.Stream(kind: .desktop, title: "Whole Desktop", width: 2436, height: 1600, fps: 60,
                                                        mbps: 15, onVirtualDisplay: false, softwareEncoder: false, onSillDisplay: true)
        sillsDisplay.sillDisplay = HostStatusSnapshot.SillDisplay(widthPt: 1218, heightPt: 800, scale: 2, hz: 60, device: "iPad mini")
        sillsDisplay.encodedFPS = 60
        // The Virtual Desktop (phase 2b): the Desktop on it, sized to the iPad mini; its menu item's subtitle says so.
        var virtualDesktop = sillsDisplay
        virtualDesktop.sillDisplay?.virtualDesktop = true
        virtualDesktop.virtualDesktop = HostStatusSnapshot.VirtualDesktop(available: true, note: nil, shown: true)
        // A device recording the stream (#284): the headline's subtitle says so and its row starts
        // "Recording"; of two devices, only the one that records.
        var recordingIPad = ipad
        recordingIPad.recording = true
        var recording = streaming
        recording.devices = [recordingIPad]
        var recordingTwo = two
        recordingTwo.devices = [recordingIPad, iphone]
        // A device's microphone that Ship Microphone hears (docs/microphone-plan.md §8): the subtitle names it and
        // its row says "Microphone"; of two devices, the one whose it is.
        var micIPhone = iphone
        micIPhone.microphone = true
        var microphoneTwo = two
        microphoneTwo.devices = [ipad, micIPhone]
        microphoneTwo.microphoneSetup = .setUp
        return [
            Sample(name: "idle", snapshot: idle),
            Sample(name: "registering", snapshot: registering),
            Sample(name: "connected", snapshot: connected),
            Sample(name: "streaming", snapshot: streaming),
            Sample(name: "still-window", snapshot: still),
            Sample(name: "two-devices", snapshot: two),
            Sample(name: "sound", snapshot: sound),
            Sample(name: "software-encoder", snapshot: software),
            Sample(name: "software-encoder-stuck", snapshot: stuck),
            Sample(name: "virtual-display-fallback", snapshot: fallback),
            Sample(name: "permissions-missing", snapshot: idle,
                   permissions: PermissionState(screenRecording: false, accessibility: false)),
            Sample(name: "test-pattern", snapshot: test,
                   permissions: PermissionState(screenRecording: false, accessibility: true)),
            Sample(name: "waiting", snapshot: waiting),
            Sample(name: "failed", snapshot: failed),
            Sample(name: "startup-error", snapshot: HostStatusSnapshot(), startupError: "POSIXErrorCode(rawValue: 22): Invalid argument"),
            Sample(name: "off-console-view", snapshot: offConsoleView),
            Sample(name: "sills-display", snapshot: sillsDisplay),
            Sample(name: "virtual-desktop", snapshot: virtualDesktop),
            Sample(name: "recording", snapshot: recording),
            Sample(name: "recording-two", snapshot: recordingTwo),
            Sample(name: "microphone", snapshot: microphoneTwo),
        ]
    }
}

// MARK: Remote access previews

extension DebugHooks {
    /// The previews' clock: 2026-09-24 16:00 UTC, so "last connected 2 minutes ago" and the
    /// countdown come out the same every run.
    static let previewNow = Date(timeIntervalSince1970: 1_790_265_600)

    static let tailscaleAddresses = [
        MacAddress(host: "mac-mini.tail1234.ts.net", kind: MacAddress.vpn, via: "Tailscale"),
        MacAddress(host: "100.101.102.103", kind: MacAddress.vpn, via: "Tailscale"),
        MacAddress(host: "fd7a:115c:a1e0::1234", kind: MacAddress.vpn, via: "Tailscale"),
        MacAddress(host: "192.168.1.20", kind: MacAddress.lan, via: "Wi\u{2011}Fi"),
    ]

    /// The keychain's refusal the unusable samples show.
    static let keychainProblem = "the key couldn’t be read: The user name or passphrase you entered is not correct."

    struct DevicesPaneSample {
        var name: String
        var snapshot: HostStatusSnapshot
        var connected: Set<String> = []
        var showsMore = false
    }

    /// pane-devices-<name>: reachable with four devices, one here now, one yesterday, one last week and one that never
    /// connected; nothing paired yet; switched off; no Tailscale; another app on the port, its row open to change; the
    /// firewall in the way; the keychain unusable; and More unfolded.
    static func devicesPaneSamples() -> [DevicesPaneSample] {
        let now = previewNow
        let pro = PairedDeviceSummary(id: "ipadpro", keyPrefix: "H4MZ8T", name: "iPad (iPad17,4)", model: "iPad17,4",
                                      pairedAt: now.addingTimeInterval(-3_600), method: PairRequest.code)
        let old = PairedDeviceSummary(id: "old", keyPrefix: "2WQ8RD", name: "Old iPhone", model: "iPhone14,2",
                                      pairedAt: now.addingTimeInterval(-90 * 86_400), method: PairRequest.qr,
                                      lastSeen: now.addingTimeInterval(-40 * 86_400), lastRoute: "through Tailscale")
        func sample(_ name: String, paired: [PairedDeviceSummary]? = nil, connected: Set<String> = [], showsMore: Bool = false,
                    firewall: FirewallRule.Verdict? = nil, _ change: (inout RemoteStatus) -> Void = { _ in }) -> DevicesPaneSample {
            var snapshot = HostStatusSnapshot()
            var r = reachable(paired: paired ?? [pairedIPhone, pairedIPad])
            change(&r)
            snapshot.remote = r
            snapshot.firewall = firewall
            return DevicesPaneSample(name: name, snapshot: snapshot, connected: connected, showsMore: showsMore)
        }
        return [
            sample("ready", paired: [pairedIPhone, pairedIPad, pro, old], connected: ["9XQ3M1"]),
            sample("empty", paired: []),
            sample("off") { $0.remoteAccess = false; $0.listener = .off },
            sample("notailscale") { $0.addresses = [] },
            sample("inuse") { $0.listener = .portInUse(7455) },
            sample("firewall", firewall: firewallSamples[0].verdict),
            sample("unavailable", paired: []) { $0.identityProblem = keychainProblem },
            sample("more", showsMore: true),
        ]
    }

    struct PrivacyPaneSample {
        var name: String
        var config = HostConfig.app
        var permissions = PermissionState(screenRecording: true, accessibility: true)
        var systemAudio = DarkenPolicy.Speakers.Access.notAsked
        var privacyLock = PrivacyLockStatus()
    }

    /// pane-privacy-<name>: as it starts; without its permissions; the screen dark and the lock on, with everything under
    /// them (docs/privacy-mode-plan.md, parts 1 and 2); their warnings: no Accessibility, speakers it may not silence, no
    /// display to take the password at (#298), a lock macOS refused.
    static func privacyPaneSamples() -> [PrivacyPaneSample] {
        var both = HostConfig.app
        both.darkenScreen = .away
        both.lockAfterSession = true
        var speakers = both
        speakers.darkenSilencesSpeakers = true
        var lockOn = PrivacyLockStatus()
        lockOn.on = true
        var noDisplay = lockOn
        noDisplay.noDisplay = true
        var failed = lockOn
        failed.failure = PrivacyPolicy.Words.unavailableReason
        let none = PermissionState(screenRecording: false, accessibility: false)
        return [
            PrivacyPaneSample(name: "start"),
            PrivacyPaneSample(name: "nopermissions", permissions: none),
            PrivacyPaneSample(name: "both", config: both, privacyLock: lockOn),
            PrivacyPaneSample(name: "warnings", config: speakers, permissions: none, systemAudio: .denied, privacyLock: noDisplay),
            PrivacyPaneSample(name: "lockfailed", config: both, privacyLock: failed),
        ]
    }

    struct PairingSample {
        var name: String
        var offer: RemoteAccess.PairingOffer
        var status: RemoteStatus
        var remoteAccess = true
    }

    /// pairing-{waiting,requested,wrong,paired,stopped,expired,remoteoff,novpn,othervpn,longname,asked,
    /// askednearby} (pairing-cablenotice is drawn on its own). A stand-in Mac key (the plan's
    /// SHA-256("mac") vector) and the plan's example code: nothing here pairs anything. The address to
    /// type is Tailscale's name with its IPv4 under it; `novpn` has no VPN, so this network's address;
    /// `othervpn` has a VPN that is not Tailscale, so this network's address with that VPN's IPv4
    /// under it; `longname` has a long MagicDNS name, 40 characters, on a port other than 7455. Not the
    /// longest there can be: LocalHostName allows 63 characters, and from about 46 with a port (52
    /// without) a name wraps after a hyphen, never cut. `asked` and `askednearby` are windows a device
    /// opened by asking at the home door.
    static func pairingSamples() -> [PairingSample] {
        let fingerprint = Data((0..<32).map { UInt8(truncatingIfNeeded: $0 &* 37 &+ 11) })
        func makeLink(port: Int, _ addresses: [String]) -> PairLink {
            let parsed = addresses.compactMap { text -> ParsedAddress? in
                if case .success(let a) = AddressParser.parse(text) { return a }
                return nil
            }
            return PairLink(fingerprint: fingerprint, secret: Data(repeating: 0x16, count: 16), name: "Mac mini", port: port, addresses: parsed)
        }
        let standard = makeLink(port: 7455, ["192.168.1.20", "mac-mini.tail1234.ts.net", "100.101.102.103"])
        let expires = previewNow.addingTimeInterval(298)
        func offer(_ requestedBy: String? = nil, link: PairLink? = nil) -> RemoteAccess.PairingOffer {
            let link = link ?? standard
            return RemoteAccess.PairingOffer(url: link.url, code: "482913557208", expiresAt: expires, requestedBy: requestedBy,
                                             port: link.port, again: false)
        }
        func status(_ pairing: RemoteStatus.Pairing, addresses: [MacAddress]? = nil, port: Int = 7455) -> RemoteStatus {
            RemoteStatus(remoteAccess: true, listener: .listening(port), addresses: addresses ?? reachable(paired: []).addresses,
                         lanAddress: "192.168.1.20", pairing: pairing)
        }
        let open = RemoteStatus.Pairing.open(requestedBy: nil, expiresAt: expires, triesLeft: 5, lastWrongFrom: nil, byDevice: false)
        let wifi = [MacAddress(host: "192.168.1.20", kind: MacAddress.lan, via: "Wi\u{2011}Fi")]
        let otherVPN = [MacAddress(host: "10.8.0.6", kind: MacAddress.vpn, via: "WireGuard")] + wifi
        let longName = "studio-macbook-pro-16-in.tail1234.ts.net"
        let long = [MacAddress(host: longName, kind: MacAddress.vpn, via: "Tailscale")] + tailscaleAddresses.dropFirst()
        let longLink = makeLink(port: 17455, [longName, "100.101.102.103", "fd7a:115c:a1e0::1234", "192.168.1.20"])
        // A window a device opened by asking at the home door: its link names no address.
        func askedOffer(_ who: String, from: String) -> RemoteAccess.PairingOffer {
            let link = makeLink(port: 7455, [])
            return RemoteAccess.PairingOffer(url: link.url, code: "482913557208", expiresAt: expires, requestedBy: who,
                                             port: link.port, again: false, byDevice: true, askedFrom: from)
        }
        func askedStatus(_ who: String) -> RemoteStatus {
            RemoteStatus(lanAddress: "192.168.1.20",
                         pairing: .open(requestedBy: who, expiresAt: expires, triesLeft: 5, lastWrongFrom: nil, byDevice: true),
                         homeDoor: .pairingRequired)
        }
        return [
            PairingSample(name: "waiting", offer: offer(), status: status(open)),
            PairingSample(name: "requested", offer: offer("iPad (iPad14,1)"),
                          status: status(.open(requestedBy: "iPad (iPad14,1)", expiresAt: expires, triesLeft: 5, lastWrongFrom: nil, byDevice: false))),
            PairingSample(name: "wrong", offer: offer(),
                          status: status(.open(requestedBy: nil, expiresAt: expires, triesLeft: 4, lastWrongFrom: "203.0.113.9", byDevice: false))),
            PairingSample(name: "paired", offer: offer(), status: status(.paired("iPad (iPad14,1)"))),
            PairingSample(name: "stopped", offer: offer(), status: status(.stopped)),
            PairingSample(name: "expired", offer: offer(), status: status(.expired)),
            PairingSample(name: "remoteoff", offer: offer(), status: status(open), remoteAccess: false),
            PairingSample(name: "novpn", offer: offer(link: makeLink(port: 7455, ["192.168.1.20"])), status: status(open, addresses: wifi)),
            PairingSample(name: "othervpn", offer: offer(link: makeLink(port: 7455, ["10.8.0.6", "192.168.1.20"])),
                          status: status(open, addresses: otherVPN)),
            PairingSample(name: "longname", offer: offer(link: longLink), status: status(open, addresses: long, port: 17455)),
            // Windows a device opened by asking at the home door: its link has no address, the
            // window no Address row and no Remote Access line (Remote Access off here, as it is at
            // most homes); over this network, and nearby (peer-to-peer Wi-Fi).
            PairingSample(name: "asked", offer: askedOffer("iPad (iPad14,1)", from: "on this network"),
                          status: askedStatus("iPad (iPad14,1)"), remoteAccess: false),
            PairingSample(name: "askednearby", offer: askedOffer("iPhone (iPhone17,1)", from: "nearby"),
                          status: askedStatus("iPhone (iPhone17,1)"), remoteAccess: false),
        ]

    }
}

/// UserDefaults that save nothing: a dictionary, for the previews (`DebugHooks.previewModel`). Every reader HostSettings
/// uses is here, since the superclass's look in the saved domains.
final class MemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:], registered: [String: Any] = [:]
    override func object(forKey key: String) -> Any? { values[key] ?? registered[key] }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
    override func set(_ value: Int, forKey key: String) { values[key] = value }
    override func set(_ value: Double, forKey key: String) { values[key] = value }
    override func removeObject(forKey key: String) { values[key] = nil }
    override func register(defaults: [String: Any]) { registered.merge(defaults) { $1 } }
    override func bool(forKey key: String) -> Bool { object(forKey: key) as? Bool ?? false }
    override func integer(forKey key: String) -> Int { object(forKey: key) as? Int ?? 0 }
    override func double(forKey key: String) -> Double { object(forKey: key) as? Double ?? 0 }
    override func string(forKey key: String) -> String? { object(forKey: key) as? String }
    override func data(forKey key: String) -> Data? { object(forKey: key) as? Data }
}
