#if DEBUG
import SwiftUI
import StreamProtocol

// Arguments the laptop deck's keyboard reads itself, for the harness's photos of the laptop pose (DEBUG builds only;
// `-Sill.laptopDeckLargeTrackpad YES` shows the large trackpad):
//
//   -SillDeckTap  "cmd,shift"        keys tapped as it appears, in order (a name twice: tapped twice), so a latch, a lock,
//                                    fn's layer or caps lock shows
//   -SillDeckPress "A,lshift"        caps drawn as if a finger were on them
//
// The names are DeckKey.id's. What the keys would send is printed ("deck: …").

enum LaptopDeckRehearsal {
    private static func names(_ key: String) -> [String] {
        (UserDefaults.standard.string(forKey: key) ?? "").split(separator: ",").map(String.init)
    }
    static let pressed = Set(names("SillDeckPress"))
    private static var done = false

    static func run(on surface: LaptopDeckSurface, layout: LaptopDeckLayout) {
        let taps = names("SillDeckTap")
        guard !done, !taps.isEmpty else { return }
        done = true
        DispatchQueue.main.async {
            for name in taps {
                if let cap = layout.caps.first(where: { $0.key.id == name }) { surface.activate(cap) }
            }
        }
    }
}
#endif
