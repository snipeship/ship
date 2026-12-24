import AppKit
import Observation
import SillHostCore
import SwiftUI

// Ship Camera in Ship for Mac (docs/iphone-mic-camera-plan.md §3): the switch and its setup in Settings › Streaming, its row in
// Settings › Permissions (AGENT-RULES rule 16), and what is behind their buttons. Every word is CameraSetup.Copy's.

/// Set up, update or remove Ship Camera, each only on the person's click: its app is copied to /Applications, where macOS
/// asks a camera extension's to be, and asks macOS itself (Sources/SillCameraApp). macOS wants the person's own yes, once, in
/// System Settings, which is opened for them.
@MainActor @Observable
final class CameraInstaller {
    private(set) var busy: CameraSetup.Action?
    private(set) var failure: String?
    /// Told after each step that may have changed what is there (StreamCoordinator.cameraSetupChanged).
    @ObservationIgnored var changed: () -> Void = {}
    @ObservationIgnored private var follow: Task<Void, Never>?

    private static let installed = URL(fileURLWithPath: CameraSetup.installedPath)

    func run(_ action: CameraSetup.Action) {
        guard busy == nil || action == .allow else { return }
        failure = nil
        if action == .allow {
            // What was asked may have been let go since (a restart, a No): asked again behind the panel it opens.
            openExtensions()
            if busy == nil, FileManager.default.fileExists(atPath: CameraSetup.installedPath) { ask(.install) }
            return
        }
        if action == .install, let why = copyToApplications() { failure = CameraSetup.Copy.failed(action, detail: why); return }
        ask(action)
    }

    /// Camera Extensions in System Settings, where the switch is.
    func openExtensions() {
        for s in ["com.apple.ExtensionsPreferences?extensionPointIdentifier=com.apple.system_extension.cmio.extension-point-identifier", "com.apple.LoginItems-Settings.extension"] {
            if let u = URL(string: "x-apple.systempreferences:" + s), NSWorkspace.shared.open(u) { return }
        }
    }

    /// The app inside Ship, copied beside the old one and put in its place whole; what went wrong, or nil.
    private func copyToApplications() -> String? {
        let files = FileManager.default, from = Bundle.main.bundleURL.appendingPathComponent(CameraSetup.bundledSubpath)
        guard let carried = CameraSetup.version(at: from.path) else { return "This copy of Ship has no Ship Camera inside." }
        let there = files.fileExists(atPath: CameraSetup.installedPath)
        if there, CameraSetup.version(at: CameraSetup.installedPath) == carried { return nil }
        if there, CameraSetup.version(at: CameraSetup.installedPath) == nil { return "Another app called Ship Camera is in Applications." }
        let new = Self.installed.deletingLastPathComponent().appendingPathComponent(".Ship Camera \(UUID().uuidString).app")
        do {
            try files.copyItem(at: from, to: new)
            if there { _ = try files.replaceItemAt(Self.installed, withItemAt: new) } else { try files.moveItem(at: new, to: Self.installed) }
            return nil
        } catch {
            try? files.removeItem(at: new)
            return error.localizedDescription
        }
    }

    private func ask(_ action: CameraSetup.Action) {
        busy = action
        let said = FileManager.default.temporaryDirectory.appendingPathComponent("ship-camera-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: said.path, contents: nil)
        // One left waiting for an answer from before gives way to this one.
        NSRunningApplication.runningApplications(withBundleIdentifier: CameraSetup.bundleID).forEach { $0.terminate() }
        let how = NSWorkspace.OpenConfiguration()
        how.arguments = [action == .remove ? "--remove" : "--add", said.path]
        how.createsNewApplicationInstance = true
        how.activates = false
        how.addsToRecentItems = false
        print("Camera: \(action.rawValue) asked of macOS.")
        NSWorkspace.shared.openApplication(at: Self.installed, configuration: how) { _, error in
            let why = error?.localizedDescription
            Task { @MainActor in if let why { self.end(action, .failed(why)) } }
        }
        follow?.cancel()
        follow = Task { [weak self] in
            var last: CameraSetup.Answer?
            // As long as macOS keeps its question; the buttons are free again once the person has to act.
            for _ in 0..<3600 {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self else { break }
                guard let now = CameraSetup.Answer.last((try? String(contentsOf: said, encoding: .utf8)) ?? ""), now != last else { continue }
                last = now
                if now == .asked { continue }
                if now == .approval {
                    self.busy = nil
                    self.changed()
                    if action == .install { self.openExtensions() }
                    continue
                }
                self.end(action, now)
                break
            }
            try? FileManager.default.removeItem(at: said)
        }
    }

    private func end(_ action: CameraSetup.Action, _ answer: CameraSetup.Answer) {
        busy = nil
        switch answer {
        case .failed(let why):
            print("Camera: \(action.rawValue) failed: \(why)")
            // macOS's number for "no": the person knows.
            failure = CameraSetup.Copy.failed(action, detail: why.first?.isNumber == true ? why.split(separator: " ", maxSplits: 1).last.map(String.init) : why)
        case .restart: failure = CameraSetup.Copy.restart
        default:
            print("Camera: \(action.rawValue) done.")
            if action == .remove, CameraSetup.version(at: CameraSetup.installedPath) != nil { try? FileManager.default.removeItem(at: Self.installed) }
        }
        changed()
    }
}

/// Settings › Streaming's section after the microphone's, in the same form.
struct CameraSection: View {
    @Binding var on: Bool
    let state: CameraSetup.State
    var busy: CameraSetup.Action?
    var failure: String?
    var run: (CameraSetup.Action) -> Void = { _ in }

    var body: some View {
        Section {
            Toggle(CameraSetup.Copy.switchTitle, isOn: $on)
            let main = on ? CameraSetup.Copy.button(state) : nil
            if on, let line = CameraSetup.Copy.line(state) {
                if state == .old { Text(line).font(.callout).foregroundStyle(.secondary) } else { Warning(line) }
            }
            if main != nil || CameraSetup.Copy.removable(state) {
                HStack(spacing: 8) {
                    if let main { Button(main) { run(CameraSetup.Copy.action(state)) } }
                    if CameraSetup.Copy.removable(state) { Button(CameraSetup.Copy.remove) { run(.remove) } }
                    if busy != nil { ProgressView().controlSize(.small) }
                }
                .disabled(busy != nil)
            }
            if let failure { Warning(failure) }
        } footer: {
            Footnote(CameraSetup.Copy.footnote, more: CameraSetup.Copy.continuity)
        }
    }
}

/// Ship Camera's row in Settings › Permissions.
struct CameraRow: View {
    let state: CameraSetup.State
    var busy = false
    let action: () -> Void

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                if CameraSetup.ready(state) {
                    Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                Button(CameraSetup.Copy.rowButton(state), action: action).disabled(busy)
            }
        } label: {
            Text(CameraSetup.Copy.rowTitle)
            Text(CameraSetup.Copy.rowExplanation)
        }
    }
}
