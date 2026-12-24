import Foundation

/// TEST ONLY: `SILL_TEST_CAMERA=FOLDER` gives a synthetic host a Ship Camera that is that folder (the feeder's `--test`): its
/// `app` says who watches, its `shown.txt` what they saw. Scripts/camera-check.
enum CameraTestHook {
    static let variable = "SILL_TEST_CAMERA"
    static func read(testHost: Bool, environment: [String: String]) -> (folder: String?, line: String?) {
        guard let f = environment[variable], !f.isEmpty else { return (nil, nil) }
        guard testHost else { return (nil, "\(variable) ignored: only a --synthetic test host takes it, never Ship.app.") }
        guard f.hasPrefix("/"), f.utf8.count <= 1024 else { return (nil, "\(variable) ignored: it takes a folder’s whole path.") }
        return (f, "TEST: this host takes devices' cameras (\(variable)): its Ship Camera is \(f).")
    }
}
