import Foundation

/// Ship Microphone's setup on this Mac (docs/microphone-plan.md §3.2, §7, §8): where the Audio Server Plug-in sits
/// inside Sill.app and where macOS loads it from, what state it is in, every word Sill for Mac says about it (the
/// Settings section and its row in Settings › Permissions, AGENT-RULES rule 16), and the scripts that install,
/// update, restart and remove it. Pure: Foundation only, checked with swiftc (Tests/checks/mic-setup).
///
/// How a person installs it (decided 2026-12-15, the plan's open question 3 settled by the brief: "an installer the
/// app runs with the system's own authorization prompt, never anything silent"): Install… runs `installScript`
/// through macOS's own administrator prompt (`do shell script … with administrator privileges`, the system's
/// Authorization Services dialog, which names Sill and asks for an administrator's password every time; Sill never
/// sees the password and keeps no right afterwards). The script copies the plug-in from the running Sill.app into a
/// folder only root can write, checks its signature there (its identifier, and with a team ID Sill's own team), and
/// only then moves it into /Library/Audio/Plug-Ins/HAL and restarts the Mac's sound (coreaudiod, which launchd
/// starts again at once). Remove… runs `removeScript` the same way. The same commands are printed in
/// docs/DEVELOPMENT.md for a person who prefers Terminal; Sill shows them nowhere and never runs anything without
/// the person's click and password.
package enum MicrophoneSetup {
    /// The plug-in's bundle inside Sill.app, and where macOS's audio server loads plug-ins from.
    package static let bundledSubpath = "Contents/Library/Audio/Ship Microphone.driver"
    package static let installedPath = "/Library/Audio/Plug-Ins/HAL/Ship Microphone.driver"
    package static let driverName = "Ship Microphone.driver"
    package static let driverBundleID = "local.snipeship.sill.microphone"
    /// The two devices' UIDs (SillMicrophone.c): what any app records from, and the hidden one only Sill plays into.
    package static let microphoneUID = "local.snipeship.sill.microphone"
    package static let feedUID = "local.snipeship.sill.microphone.feed"

    /// Where Ship Microphone stands.
    package enum State: String, Equatable, Sendable, CaseIterable {
        /// This copy of Sill carries no plug-in (the bare SillMenuBar binary of a source build): nothing to install.
        case unavailable
        /// Not in /Library/Audio/Plug-Ins/HAL.
        case missing
        /// There, but its devices are not: the Mac's sound has not restarted since it was installed.
        case notLoaded
        /// Loaded, older than the copy in this Sill.app. It still works (the contract is only the two UIDs and the
        /// format); an update is offered.
        case old
        /// Loaded, this Sill's version or newer.
        case setUp
    }

    /// The state from what was read: the installed bundle's CFBundleVersion (nil: not installed), the one inside
    /// this Sill.app (nil: none inside), and whether the feed device is found by its UID.
    package static func state(installed: Int?, bundled: Int?, feedFound: Bool) -> State {
        guard let installed else { return bundled == nil ? .unavailable : .missing }
        guard feedFound else { return .notLoaded }
        if let bundled, installed < bundled { return .old }
        return .setUp
    }

    /// Whether Sill can play into it now: loaded, whatever its version.
    package static func ready(_ s: State) -> Bool { s == .setUp || s == .old }

    /// A bundle's CFBundleVersion as a build number: the digits of a whole number, nothing else.
    package static func buildNumber(_ value: Any?) -> Int? {
        if let n = value as? Int { return n >= 0 ? n : nil }
        guard let s = value as? String, !s.isEmpty, s.count <= 9, s.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(s)
    }

    // MARK: Words

    package enum Copy {
        /// Settings › Streaming's switch (HostConfig.deviceMicrophone, off unless turned on) and its footnote.
        package static let switchTitle = "Use iPhone and iPad microphones (beta)"
        package static let footnote = "Beta. An iPhone or iPad with Share Microphone on in its Ship settings sends what its microphone hears to this Mac as “Ship Microphone”: choose it in the app you use, as any microphone. One device at a time. Nothing is recorded or saved. If apps also list your iPhone’s own microphone, that is Apple’s Continuity Camera; you can turn it off on the iPhone in Settings › General › AirPlay & Continuity."
        /// The section's line under the switch, while it is on; nil when there is nothing to say.
        package static func line(_ s: State) -> String? {
            switch s {
            case .unavailable: return "This copy of Ship has no Ship Microphone inside. It comes with Ship.app."
            case .missing: return "Ship Microphone isn’t installed. Installing it asks for an administrator’s password and restarts this Mac’s sound for a moment."
            case .notLoaded: return "Ship Microphone is installed but hasn’t started. Restart this Mac’s sound, or restart the Mac."
            case .old: return "Ship Microphone works, and an update for this version of Ship is ready."
            case .setUp: return nil
            }
        }
        /// The section's button for each state (nil: none), and the one that removes it while it is installed.
        package static func button(_ s: State) -> String? {
            switch s {
            case .unavailable, .setUp: return nil
            case .missing: return install
            case .notLoaded: return restart
            case .old: return update
            }
        }
        package static let install = "Install Ship Microphone…"
        package static let update = "Update Ship Microphone…"
        package static let restart = "Restart Sound…"
        package static let remove = "Remove Ship Microphone…"
        package static func removable(_ s: State) -> Bool { s == .notLoaded || s == .old || s == .setUp }

        /// Settings › Permissions' row (AGENT-RULES rule 16): its name, what it is for, its status in plain words, the
        /// button. Shown while the switch is on or the plug-in is installed (`rowShown`).
        package static let rowTitle = "Ship Microphone"
        package static let rowExplanation = "An audio device Ship installs once, with an administrator’s password, so apps on this Mac can use an iPhone’s or iPad’s microphone."
        package static func rowShown(switchOn: Bool, _ s: State) -> Bool { s != .unavailable && (switchOn || removable(s)) }
        package static func rowAllowed(_ s: State) -> Bool { ready(s) }
        /// The row's right side when it is not "Installed": its button (the same as the section's, or, once set
        /// up, the way to its place in System Settings).
        package static func rowButton(_ s: State) -> String {
            switch s {
            case .missing, .unavailable: return "Install…"
            case .notLoaded: return "Restart Sound…"
            case .old: return "Update…"
            case .setUp: return openSound
            }
        }
        package static let installed = "Installed"
        /// Said in place of any of them while an app records: restarting the sound would cut its call.
        package static let recording = "An app is using a microphone now. Try again when its call or recording ends."
        /// Under the switch while macOS has not let Ship silence the speakers (DarkenPolicy.Speakers.call).
        package static let echo = "To keep people on a call from hearing themselves, Ship can silence this Mac’s own speakers while your iPhone plays the call. Allow System Audio Recording in Settings › Privacy."
        package static let openSound = "Open Sound Settings…"

        /// macOS's administrator prompt carries this line under its own "Ship wants to make changes."
        package static let installPrompt = "Ship is installing Ship Microphone, so apps on this Mac can use your iPhone’s or iPad’s microphone. This Mac’s sound restarts for a moment."
        package static let removePrompt = "Ship is removing Ship Microphone. This Mac’s sound restarts for a moment."
        package static let restartPrompt = "Ship is restarting this Mac’s sound so Ship Microphone starts."
        /// A failure, under the section's buttons (never an alert); the person's Cancel says nothing.
        package static func failed(_ what: Action, detail: String?) -> String {
            let head: String
            switch what {
            case .install: head = "Ship Microphone wasn’t installed."
            case .remove: head = "Ship Microphone wasn’t removed."
            case .restart: head = "This Mac’s sound wasn’t restarted."
            }
            guard let detail, !detail.isEmpty else { return head }
            return head + " " + String(detail.prefix(200))
        }

        /// The menu's line while a device's microphone is Ship Microphone's input, and its row's word.
        package static func inUse(device: String?) -> String { "Ship Microphone hears \(device ?? "a device")." }
        package static let rowWord = "Microphone"
    }

    // MARK: Scripts

    package enum Action: String, Equatable, Sendable { case install, remove, restart }

    /// The shell script for `action`, run as root by macOS's administrator prompt. `app` is the running Sill.app's
    /// path; `team` its signing team (a ten-character team ID), nil for an ad hoc build, which then checks the
    /// identifier alone. Nil when `app` or `team` is not one Sill would ever have.
    package static func script(_ action: Action, app: String, team: String?) -> String? {
        switch action {
        case .remove:
            return "set -eu; /bin/rm -rf \(quote(installedPath)); /usr/bin/killall coreaudiod || true"
        case .restart:
            return "/usr/bin/killall coreaudiod"
        case .install:
            let app = app.hasSuffix("/") ? String(app.dropLast()) : app
            guard app.hasPrefix("/"), app.hasSuffix(".app"), !app.contains("\0"), !app.contains("\n") else { return nil }
            if let team, !validTeam(team) { return nil }
            let source = app + "/" + bundledSubpath
            let folder = (installedPath as NSString).deletingLastPathComponent
            return [
                "set -eu",
                "umask 022",
                "tmp=$(/usr/bin/mktemp -d /private/tmp/sill-microphone.XXXXXX)",
                "trap '/bin/rm -rf \"$tmp\"' EXIT",
                // A copy only root can change, checked before it goes anywhere the audio server looks.
                "/usr/bin/ditto --noextattr --noqtn \(quote(source)) \"$tmp/\(driverName)\"",
                "/usr/sbin/chown -R root:wheel \"$tmp\"",
                "/usr/bin/codesign --verify --strict -R=\(quote(requirement(team: team))) \"$tmp/\(driverName)\"",
                "/bin/mkdir -p \(quote(folder))",
                // The old one aside, never written over in place: the audio server still runs its code until it restarts.
                // Put back should the new one not go in.
                "if [ -e \(quote(installedPath)) ]; then /bin/mv \(quote(installedPath)) \"$tmp/old\"; fi",
                "/bin/mv \"$tmp/\(driverName)\" \(quote(installedPath)) || { [ ! -e \"$tmp/old\" ] || /bin/mv \"$tmp/old\" \(quote(installedPath)); exit 1; }",
                "/usr/bin/killall coreaudiod || true",
            ].joined(separator: "; ")
        }
    }

    /// The code requirement the copy must meet: Ship Microphone's identifier, and with a team, Sill's team's
    /// certificate from Apple (Developer ID or Apple Development).
    package static func requirement(team: String?) -> String {
        let id = "identifier \"\(driverBundleID)\""
        guard let team else { return id }
        return id + " and anchor apple generic and certificate leaf[subject.OU] = \"\(team)\""
    }

    /// A team ID: ten capital letters and digits.
    package static func validTeam(_ team: String) -> Bool {
        team.count == 10 && team.allSatisfy { ($0.isASCII && $0.isUppercase) || ($0.isASCII && $0.isNumber) }
    }

    /// `s` as one shell word: single quotes, each single quote inside closed, escaped and reopened.
    package static func quote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// The AppleScript that runs `script` through macOS's administrator prompt with `prompt` under its title.
    package static func appleScript(_ script: String, prompt: String) -> String {
        "do shell script \(appleScriptString(script)) with prompt \(appleScriptString(prompt)) with administrator privileges"
    }

    /// `s` as an AppleScript string literal: backslashes and double quotes escaped, in double quotes.
    package static func appleScriptString(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
