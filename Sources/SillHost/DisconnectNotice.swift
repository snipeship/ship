import Foundation
import StreamProtocol

/// Disconnect, in the Mac's menu: the words a device gets as this Mac ends its session kindly. Kind 22 as it is, with a
/// reason no device knew before (additive on the wire, docs/COMPATIBILITY.md): every device from 2026-09-25 on shows a
/// reason it does not know by its `message`, goes home, and reconnects only when `reconnect` is true (GoodbyePolicy), so
/// this one does not come back until the person taps the Mac. An older device knows only the reason's name, says the Mac
/// disconnected and dials again, as it does for any reason of its day's but "removed". It stays paired: nothing about who may connect changes.
/// Pure (Foundation and StreamProtocol), checked through the device's own rule in Tests/checks/mac-app.
extension Goodbye {
    static let disconnected = "disconnected"

    /// "MacBook Pro ended the session. Tap it to connect again."
    static func disconnected(mac: String) -> Goodbye {
        Goodbye(reason: disconnected, message: "\(mac) ended the session. Tap it to connect again.", reconnect: false)
    }
}
