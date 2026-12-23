import AppKit
import Foundation

/// AeroSpace's own command-line tool, run by Ship while AeroSpace runs (AeroSpacePlan says what is asked). Each command is a
/// process of its own, about 15 ms, one at a time on this object's queue and never on the main thread; one that does not
/// answer within two seconds is ended and counts as refused.
final class AeroSpace: @unchecked Sendable {
    static let bundleID = "bobko.aerospace"
    private static let places = ["/opt/homebrew/bin/aerospace", "/usr/local/bin/aerospace"]
    private static let answer: TimeInterval = 2

    private let queue = DispatchQueue(label: "sill.aerospace")
    /// The events' process, and whether they are wanted. `queue` only.
    private var watcher: Process?
    private var watched: (@Sendable () -> Void)?

    static var tool: String? { places.first { FileManager.default.isExecutableFile(atPath: $0) } }

    /// Running, with its tool where it installs it. Asked each time: the person starts and quits it as they like.
    static var runs: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty && tool != nil }

    private static func process(_ arguments: [String]) -> (Process, Pipe)? {
        guard let tool else { return nil }
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        return (p, out)
    }

    /// Its output, or nil: refused, not there, or no answer in time. `queue` only.
    private func run(_ arguments: [String]) -> Data? {
        guard let (p, out) = Self.process(arguments) else { return nil }
        guard (try? p.run()) != nil else { return nil }
        let late = DispatchWorkItem { p.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.answer, execute: late)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        late.cancel()
        return p.terminationStatus == 0 && p.terminationReason == .exit ? data : nil
    }

    func state() async -> AeroSpacePlan.State? {
        await withCheckedContinuation { c in
            queue.async {
                guard Self.runs, let m = self.run(AeroSpacePlan.monitorsQuery), let s = self.run(AeroSpacePlan.spacesQuery),
                      let w = self.run(AeroSpacePlan.windowsQuery) else { return c.resume(returning: nil) }
                c.resume(returning: AeroSpacePlan.state(monitors: m, spaces: s, windows: w))
            }
        }
    }

    /// The steps in order; false once a needed one, and what it has instead, is refused.
    func ask(_ steps: [AeroSpacePlan.Step]) async -> Bool {
        await withCheckedContinuation { c in
            queue.async {
                for s in steps where self.run(s.command) == nil {
                    if let other = s.orElse, self.run(other) != nil { continue }
                    if s.needed { return c.resume(returning: false) }
                }
                c.resume(returning: true)
            }
        }
    }

    /// `changed` at each of AeroSpace's events, on a queue of its own, until `nil`. Its process ends with AeroSpace, and is
    /// started again by the next call.
    func watch(_ changed: (@Sendable () -> Void)?) {
        queue.async {
            self.watched = changed
            guard changed != nil else {
                self.watcher?.terminate()
                self.watcher = nil
                return
            }
            guard self.watcher?.isRunning != true, Self.runs,
                  let (p, out) = Self.process(["subscribe", "--no-send-initial", "focus-changed", "focused-workspace-changed", "focused-monitor-changed"])
            else { return }
            out.fileHandleForReading.readabilityHandler = { h in
                if h.availableData.isEmpty { h.readabilityHandler = nil; return }
                self.queue.async { self.watched?() }
            }
            if (try? p.run()) != nil { self.watcher = p }
        }
    }

    /// Quit: the events' process never outlives Ship.
    func end() { queue.sync { watcher?.terminate(); watcher = nil; watched = nil } }
}
