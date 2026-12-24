// Ship Camera.app: carries the camera extension, and asks macOS to add or remove it. A person never opens it: Ship does, from
// its settings, with where to write what macOS said. It is an app of its own so that its profile, which runs out once a year,
// can never keep Ship itself from opening.
//   --add FILE | --remove FILE     a word a line: asked, approval, done, restart, or failed and why
import AppKit
import SystemExtensions

let identifier = "local.snipeship.sill.camera.extension"
let args = CommandLine.arguments

final class Asker: NSObject, OSSystemExtensionRequestDelegate {
    let file: String
    init(_ file: String) { self.file = file }
    func say(_ s: String) {
        guard let h = FileHandle(forWritingAtPath: file) else { return }
        h.seekToEndOfFile()
        h.write(Data((s + "\n").utf8))
        try? h.close()
    }
    func ask(add: Bool) {
        let r = add ? OSSystemExtensionRequest.activationRequest(forExtensionWithIdentifier: identifier, queue: .main)
            : .deactivationRequest(forExtensionWithIdentifier: identifier, queue: .main)
        r.delegate = self
        say("asked")
        OSSystemExtensionManager.shared.submitRequest(r)
    }
    func request(_ request: OSSystemExtensionRequest, actionForReplacingExtension existing: OSSystemExtensionProperties,
                 withExtension ext: OSSystemExtensionProperties) -> OSSystemExtensionRequest.ReplacementAction { .replace }
    /// It goes on waiting: the answer comes once the person has allowed it, whenever that is.
    func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) { say("approval") }
    func request(_ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
        say(result == .completed ? "done" : "restart")
        exit(0)
    }
    func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
        say("failed \((error as NSError).code) \(error.localizedDescription)")
        exit(1)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
var asker: Asker?
if args.count == 3, args[1] == "--add" || args[1] == "--remove" {
    asker = Asker(args[2])
    asker?.ask(add: args[1] == "--add")
} else {
    app.activate(ignoringOtherApps: true)
    let a = NSAlert()
    a.messageText = "Ship Camera is part of Ship"
    a.informativeText = "To use your iPhone’s camera on this Mac, open Ship’s settings, then Streaming."
    a.runModal()
    exit(0)
}
app.run()
