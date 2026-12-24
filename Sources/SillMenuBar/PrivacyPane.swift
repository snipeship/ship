import SwiftUI
import SillHostCore

/// Settings › Privacy, live: the permissions (PermissionsModel), and what the settings and the host's status say of the
/// screen and the lock. Opening the pane looks again at whether this Mac has a display to type its password at (the
/// lock's warning).
struct LivePrivacyPane: View {
    let model: AppModel
    @Bindable var settings: HostSettings

    var body: some View {
        PrivacyPane(config: $settings.config,
                    darkenScreen: $settings.darkenScreenOn,
                    darkenOnlyAway: $settings.darkenOnlyAway,
                    showPairingWindowToScreenSharing: $settings.showPairingWindowToScreenSharing,
                    systemAudio: model.permissions.systemAudio,
                    privacyLock: model.coordinator?.status.snapshot.privacyLock ?? PrivacyLockStatus(),
                    accessibility: model.permissions.accessibility,
                    askForSystemAudio: { model.permissions.requestSystemAudio() }) {
            PermissionsSection(model: model)
        }
        .onAppear { model.coordinator?.lookAtDisplaysForLock() }
    }
}

/// The Privacy pane: what macOS lets Ship do; what people near this Mac see while it is used from afar (Darken this
/// Mac's screen, docs/privacy-mode-plan.md, part 2, and Lock this Mac when the last device leaves, part 1); and what
/// others can see of it through Ship (docs/off-console-plan.md; issue #108). At once, no restart; every switch here is
/// the Mac's alone. Values in, actions out, so the previews can draw every state.
struct PrivacyPane<Permissions: View>: View {
    @Binding var config: HostConfig
    /// `HostSettings.darkenScreenOn` and `darkenOnlyAway`: the switch and the scope it keeps while it is off.
    @Binding var darkenScreen: Bool
    @Binding var darkenOnlyAway: Bool
    /// Screen Sharing and other remote desktop apps show the pairing window (off by default).
    @Binding var showPairingWindowToScreenSharing: Bool
    var systemAudio: DarkenPolicy.Speakers.Access = .unavailable
    /// The lock's state as the host runs it: its warning (no display to type the password at, or the last lock
    /// that failed).
    var privacyLock = PrivacyLockStatus()
    /// Sill has Accessibility (PermissionsModel): without it a key on the dark Mac goes unnoticed, so the darkening's
    /// section says so while keys lock.
    var accessibility = true
    var askForSystemAudio: () -> Void = {}
    @ViewBuilder var permissions: Permissions

    /// Silence this Mac's speakers too, whose own click asks for System Audio Recording.
    private var silencesSpeakers: Binding<Bool> {
        Binding(get: { config.darkenSilencesSpeakers },
                set: { on in
                    config.darkenSilencesSpeakers = on
                    if on { askForSystemAudio() }
                })
    }

    var body: some View {
        Form {
            permissions
            Section {
                Toggle(DarkenPolicy.Words.toggle, isOn: $darkenScreen)
                if darkenScreen {
                    Toggle(DarkenPolicy.Words.awayToggle, isOn: $darkenOnlyAway)
                    Toggle(DarkenPolicy.Words.keysToggle, isOn: $config.darkenKeysLock)
                    if config.darkenKeysLock, !accessibility {
                        Warning(DarkenPolicy.Words.accessibilityWarning)
                    }
                    Toggle(DarkenPolicy.Words.voiceOverToggle, isOn: $config.darkenVoiceOverLocks)
                    if DarkenPolicy.Speakers.offered(systemAudio) {
                        Toggle(DarkenPolicy.Speakers.toggle, isOn: silencesSpeakers)
                        if config.darkenSilencesSpeakers, let warning = DarkenPolicy.Speakers.warning(systemAudio) {
                            Warning(warning)
                        }
                    }
                    Toggle(DarkenPolicy.Words.pointerToggle, isOn: $config.darkenHidesPointer)
                    Picker(DarkenPolicy.Words.waitPicker, selection: $config.darkenWait) {
                        ForEach(HostConfig.DarkenWait.allCases, id: \.self) { wait in
                            Text(DarkenPolicy.Words.waitChoice(wait)).tag(wait)
                        }
                    }
                    if config.darkenWait == .short {
                        Toggle(DarkenPolicy.Words.dropsToggle, isOn: $config.darkenCoversDrops)
                    }
                }
            } footer: {
                if darkenScreen {
                    Footnote("People near this Mac see black while you use it from afar.",
                             more: DarkenPolicy.Words.footnoteOn(onlyAway: darkenOnlyAway, keysLock: config.darkenKeysLock,
                                                                 wait: config.darkenWait.seconds, lock: config.lockAfterSession,
                                                                 drops: config.darkenCoversDrops))
                } else {
                    Footnote(DarkenPolicy.Words.footnoteOff)
                }
            }
            Section {
                Toggle(PrivacyPolicy.Words.toggle, isOn: $config.lockAfterSession)
                if config.lockAfterSession {
                    Toggle(PrivacyPolicy.Words.sleepToggle, isOn: $config.lockSleepsDisplay)
                    Toggle(PrivacyPolicy.Words.awayToggle, isOn: $config.lockOnlyAfterAway)
                    // Run 9: only with darkening on, which tells the lock each unlock.
                    if darkenScreen {
                        Toggle(PrivacyPolicy.Words.unlockHereToggle, isOn: $config.lockNotAfterUnlockHere)
                    }
                    // Noah, 2026-12-08: "Make it a choice of 5 or 30 like darkening has" (its footnote says a drop's 30).
                    Picker(PrivacyPolicy.Words.waitPicker, selection: $config.lockWait) {
                        ForEach(HostConfig.LockWait.allCases, id: \.self) { wait in
                            Text(PrivacyPolicy.Words.seconds(wait.seconds)).tag(wait)
                        }
                    }
                    if let warning = privacyLock.warning { Warning(warning) }
                }
            } footer: {
                if config.lockAfterSession {
                    Footnote("This Mac locks itself once you’re done.",
                             more: PrivacyPolicy.Words.footnoteOn(config.lockWait.seconds, drop: PrivacyPolicy.grace, sleeps: config.lockSleepsDisplay,
                                                                  onlyAway: config.lockOnlyAfterAway,
                                                                  unlockHere: darkenScreen && config.lockNotAfterUnlockHere))
                } else {
                    Footnote(PrivacyPolicy.Words.footnoteOff)
                }
            }
            Section {
                Toggle("Show this account while another user is on the screen", isOn: $config.offConsoleView)
                Toggle("Show the pairing window to screen sharing", isOn: $showPairingWindowToScreenSharing)
            } footer: {
                Footnote("For a Mac you reach only from afar.",
                         more: "While another user, or the login window, is on this Mac’s screen, devices see this account’s own desktop and windows instead of nothing: not what the screen shows, and nothing they tap or type reaches this account until it’s back on the screen.",
                         "Showing the pairing window lets you pair while you use this Mac through Screen Sharing or another remote desktop app. While it’s on, anyone who can see this Mac’s screen remotely can read the code. Devices streaming this Mac never show the window.")
            }
        }
    }
}

/// What macOS lets Ship do, each with its state and the one button that changes it.
struct PermissionsSection: View {
    let model: AppModel

    var body: some View {
        let permissions = model.permissions
        Section {
            PermissionRow(title: "Screen Recording", allowed: permissions.screenRecording,
                          explanation: PermissionWords.screenRecording,
                          button: model.settings.askedScreenRecording ? "Open System Settings…" : "Allow…") {
                permissions.requestScreenRecording()
            }
            if permissions.relaunchSuggested, !permissions.screenRecording {
                LabeledContent(PermissionWords.relaunch) {
                    Button(permissions.canRelaunch ? "Relaunch Ship" : "Quit Ship") { permissions.relaunch() }
                }
            }
            PermissionRow(title: "Accessibility", allowed: permissions.accessibility,
                          explanation: PermissionWords.accessibility,
                          button: model.settings.askedAccessibility ? "Open System Settings…" : "Allow…") {
                permissions.requestAccessibility()
            }
            // Run 9 of PR #400 (AGENT-RULES rule 16): Silence this Mac's speakers too's, where it is offered (14.2 on).
            if DarkenPolicy.Speakers.offered(permissions.systemAudio) {
                PermissionRow(title: DarkenPolicy.Speakers.rowTitle, allowed: DarkenPolicy.Speakers.rowAllowed(permissions.systemAudio),
                              explanation: DarkenPolicy.Speakers.rowExplanation,
                              button: DarkenPolicy.Speakers.rowButton(permissions.systemAudio)) {
                    permissions.requestSystemAudio()
                }
            }
            // Ship Microphone, while it is turned on or installed: installed once, with an administrator's password.
            let microphone = model.coordinator?.status.snapshot.microphoneSetup ?? .unavailable
            if MicrophoneSetup.Copy.rowShown(switchOn: model.settings.config.deviceMicrophone, microphone) {
                MicrophoneRow(state: microphone, busy: model.microphoneInstaller.busy != nil) {
                    switch microphone {
                    case .setUp: model.microphoneInstaller.openSoundSettings()
                    case .notLoaded: model.microphoneInstaller.run(.restart)
                    case .missing, .old: model.microphoneInstaller.run(.install)
                    case .unavailable: break
                    }
                }
            }
            let camera = model.coordinator?.status.snapshot.cameraSetup ?? .unavailable
            if CameraSetup.Copy.rowShown(switchOn: model.settings.config.deviceCamera, camera) {
                CameraRow(state: camera, busy: model.cameraInstaller.busy != nil) {
                    model.cameraInstaller.run(camera == .setUp || camera == .waiting ? .allow : .install)
                }
            }
            // AGENT-RULES rule 16: Removable Volumes, for the Apps list's external drives (#370) and a files folder on one (#391).
            RemovableVolumesRow(access: permissions.removableVolumes) {
                permissions.openPrivacyPane(RemovableVolumesPermission.anchor)
            }
        } header: {
            Text("What Ship can do")
        } footer: {
            Footnote("Nothing is recorded or saved. The picture and the sound go straight to your devices.",
                     more: "Access belongs to Ship itself. Access you gave Terminal for the SillHost command-line tool doesn’t carry over.")
        }
    }
}

/// Why Ship needs its two permissions: the same words in Privacy and in the welcome window.
enum PermissionWords {
    static let screenRecording = "Shows your windows and desktop on your devices, and sends their sound."
    static let accessibility = "Lets your devices click, scroll and type here, and Ship move the window it streams."
    static let relaunch = "Screen Recording starts working once Ship opens again."
}

/// A permission that is given.
private struct Allowed: View {
    let word: String
    init(_ word: String) { self.word = word }
    var body: some View {
        HStack(spacing: 6) {
            StateSymbol(.good)
            Text(word).foregroundStyle(.secondary)
        }
    }
}

/// One permission's row (Settings › Privacy; DebugHooks draws System Audio Recording's in each state).
struct PermissionRow: View {
    let title: String
    let allowed: Bool
    let explanation: String
    let button: String
    let action: () -> Void

    var body: some View {
        LabeledContent {
            if allowed {
                Allowed("Allowed")
            } else {
                HStack(spacing: 6) {
                    StateSymbol(.needsYou)
                    Button(button, action: action)
                }
            }
        } label: {
            Text(title)
            Text(explanation)
        }
    }
}

/// Removable Volumes' row (Settings › Privacy; AGENT-RULES rule 16) in the form of PermissionRow, with a third
/// state: plain words while macOS has not asked, when Sill is not yet listed in Files & Folders
/// (RemovableVolumesPermission.status). DebugHooks draws it in each state.
struct RemovableVolumesRow: View {
    let access: RemovableVolumesPermission.Access
    let open: () -> Void

    var body: some View {
        LabeledContent {
            switch RemovableVolumesPermission.status(access) {
            case .allowed:
                Allowed(RemovableVolumesPermission.allowed)
            case .button(let title, let warning):
                HStack(spacing: 6) {
                    if warning {
                        StateSymbol(.needsYou)
                    }
                    Button(title, action: open)
                }
            case .words(let words):
                Text(words)
                    .foregroundStyle(.secondary)
            }
        } label: {
            Text(RemovableVolumesPermission.title)
            Text(RemovableVolumesPermission.explanation)
        }
    }
}
