import Foundation

/// A separate away quality in Ship's saved settings (`HostConfig.awayBitrate`, `awayCaptureScale`): there only where a
/// person or a device chose one before Ship had one Quality and one Resolution. No default is registered for either
/// key, so a key that is there was chosen, and is honoured; reading writes nothing; and giving the value up (a pick in
/// the menu or in Settings, which is for every connection) removes the key rather than saving another. The two stand
/// alone: a Mac with only the first saved follows Resolution for the second. Foundation alone, so
/// Tests/checks/mac-app reads and writes it with a defaults domain of its own.
enum SavedAway {
    static let bitrateKey = "awayBitrate", captureScaleKey = "awayCaptureScale"

    /// The typed readers, not a cast: a launch argument's value (`-awayBitrate 8000000`) is a string.
    static func bitrate(in defaults: UserDefaults) -> Int? {
        defaults.object(forKey: bitrateKey) == nil ? nil : defaults.integer(forKey: bitrateKey)
    }

    static func captureScale(in defaults: UserDefaults) -> Double? {
        defaults.object(forKey: captureScaleKey) == nil ? nil : defaults.double(forKey: captureScaleKey)
    }

    static func save(bitrate: Int?, in defaults: UserDefaults) {
        if let bitrate { defaults.set(bitrate, forKey: bitrateKey) } else { defaults.removeObject(forKey: bitrateKey) }
    }

    static func save(captureScale: Double?, in defaults: UserDefaults) {
        if let captureScale { defaults.set(captureScale, forKey: captureScaleKey) } else { defaults.removeObject(forKey: captureScaleKey) }
    }
}
