import CoreAudio
import Foundation

/// Run 9 of PR #400 (known defect 2): this Mac's speakers, silenced while dark with Silence this Mac's speakers too on
/// (DarkenPolicy.Speakers decides; PrivacyScreen follows it). Sill.app's seam is SpeakerTap; every other host's is
/// DrySpeakers, which says what it would do. On the main actor, as PrivacyScreen calls it.
protocol SpeakerSeam: AnyObject {
    /// Silence what this Mac plays through, its own speakers alone, or nothing; each said once in the log.
    func silence(_ what: DarkenPolicy.Speakers.Silence)
}

/// Every host but Sill.app itself: the lines alone.
final class DrySpeakers: SpeakerSeam {
    func silence(_ what: DarkenPolicy.Speakers.Silence) {
        switch what {
        case .none: print(DarkenPolicy.Speakers.dryPlay)
        case .all: print(DarkenPolicy.Speakers.drySilence)
        case .builtIn: print(DarkenPolicy.Speakers.drySilenceCall)
        }
    }
}

/// Sill.app's: a process tap of what every app plays to the default output device, that device alone (a tap of
/// everything also muted Ship Microphone's hidden feed: found on this Mac, 2026-12-22), private and muted while it is read
/// (`mutedWhenTapped`), in a private aggregate device clocked by the same device, whose IOProc reads each buffer and drops
/// it; made again when the default changes. Nothing is kept,
/// recorded or sent: the device's sound is still ScreenCaptureKit's, as before. The output device's own volume and mute
/// are never touched: when the IOProc stops, Sill quits or crashes, the tap goes with it and the speakers play again.
/// NEVER run by an agent (AGENT-RULES rule 6); Noah's probe, Scripts/privacy-probe/speakers.sh, answers what only a
/// real Mac can (the speakers silent, and whether ScreenCaptureKit still hears the apps a tap mutes).
@available(macOS 14.2, *)
final class SpeakerTap: SpeakerSeam {
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var proc: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "me.saffer.sill.speakers", qos: .userInitiated)

    private var wanted = DarkenPolicy.Speakers.Silence.none
    private var tapped: String?
    private var follower: AudioObjectPropertyListenerBlock?

    func silence(_ what: DarkenPolicy.Speakers.Silence) {
        let was = wanted
        wanted = what
        if what != .none, was == .none { follow(true) }
        if what == .none { follow(false) }
        retap(say: what != was)
    }

    /// The tap on the output device in use now, none when it is not one to silence.
    private func retap(say: Bool) {
        let uid = wanted == .none ? nil : Self.defaultOutputUID().flatMap { DarkenPolicy.Speakers.covers(wanted, uid: $0) ? $0 : nil }
        let silent = tapped != nil
        if uid != tapped {
            stop()
            if let uid { start(uid) }
        }
        if tapped != nil, say || !silent {
            print(wanted == .builtIn ? DarkenPolicy.Speakers.silencingCall : DarkenPolicy.Speakers.silencing)
        } else if silent, tapped == nil {
            print(DarkenPolicy.Speakers.playing)
        }
    }

    private static let defaultOutput = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                                  mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    private func follow(_ on: Bool) {
        var address = Self.defaultOutput
        if let f = follower {
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, f)
            follower = nil
        }
        guard on else { return }
        let f: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.retap(say: false) }
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, f) == noErr { follower = f }
    }

    private func start(_ output: String) {
        let description = CATapDescription(excludingProcesses: [], deviceUID: output, stream: 0)
        description.name = "Ship: this Mac’s speakers, silenced"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        var status = AudioHardwareCreateProcessTap(description, &tap)
        guard status == noErr else { return fail("the tap", status) }
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Ship speakers",
            kAudioAggregateDeviceUIDKey: "me.saffer.sill.speakers.\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
            kAudioAggregateDeviceMainSubDeviceKey: output,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: output]],
        ]
        status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device)
        guard status == noErr else { return fail("its device", status) }
        // Read and dropped: the tap mutes only while it is read.
        status = AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue) { _, _, _, _, _ in }
        guard status == noErr, let proc else { return fail("its reader", status) }
        status = AudioDeviceStart(device, proc)
        guard status == noErr else { return fail("its start", status) }
        tapped = output
    }

    private func fail(_ step: String, _ status: OSStatus) {
        print(DarkenPolicy.Speakers.couldNotSilence(step, status))
        stop()
    }

    private func stop() {
        tapped = nil
        if let proc {
            AudioDeviceStop(device, proc)
            AudioDeviceDestroyIOProcID(device, proc)
            self.proc = nil
        }
        if device != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(device)
            device = AudioObjectID(kAudioObjectUnknown)
        }
        if tap != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tap)
            tap = AudioObjectID(kAudioObjectUnknown)
        }
    }

    private static func defaultOutputUID() -> String? {
        var address = defaultOutput     // what apps play to; the system's own is the alerts' device
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr,
              id != kAudioObjectUnknown else { return nil }
        address.mSelector = kAudioDevicePropertyDeviceUID
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &uid) == noErr else { return nil }
        return uid?.takeRetainedValue() as String?
    }
}

/// System Audio Recording for Sill (TCC's kTCCServiceAudioCapture). macOS has no public call to read or ask for it, so
/// this reads TCC.framework's preflight and request where they are found (as Sill reads the window server's private
/// pointer calls), and says `unknown` where they are not; before macOS 14.2 it is `unavailable`. A read never prompts.
package enum AudioCaptureAccess {
    private typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int
    private typealias Request = @convention(c) (CFString, CFDictionary?, @escaping @convention(block) (Bool) -> Void) -> Void
    private static let service = "kTCCServiceAudioCapture" as CFString
    private static let tcc: (preflight: Preflight?, request: Request?) = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW) else { return (nil, nil) }
        return (dlsym(handle, "TCCAccessPreflight").map { unsafeBitCast($0, to: Preflight.self) },
                dlsym(handle, "TCCAccessRequest").map { unsafeBitCast($0, to: Request.self) })
    }()

    package static func read() -> DarkenPolicy.Speakers.Access {
        guard #available(macOS 14.2, *) else { return .unavailable }
        guard let preflight = tcc.preflight else { return .unknown }
        switch preflight(service, nil) {
        case 0: return .allowed
        case 1: return .denied
        default: return .notAsked
        }
    }

    /// macOS's own alert, once; false where TCC's request is not found (the caller opens System Settings instead).
    package static func request(_ answered: @escaping @Sendable (Bool) -> Void) -> Bool {
        guard #available(macOS 14.2, *), let request = tcc.request else { return false }
        request(service, nil) { granted in answered(granted) }
        return true
    }
}
