// AppIconChoice (iOSClient/AppIconChoice.swift) on its own, and the build's wiring of the icons it names: the
// Home Screen icon of Ship for iPhone and iPad, the person's choice under Look and feel
// (docs/app-icons-plan.md).
//   - The choices: the porthole first, the primary icon and what a new install shows; seven alternates, each with
//     its name, in Settings' order; their names, previews and ids each its own.
//   - The words: each title its theme's, VoiceOver's, each tile's hint, the refusal; no one's name on any of them.
//   - Which icon shows: no name, each alternate's name, and names this build does not ship (a later icon's, the
//     primary's own name, an empty one, a raw value, another case): the porthole for every unknown one.
//   - What a tap asks: every choice from every name, nothing when that very icon is set, the porthole clearing
//     an unknown name; a round trip for each choice; whether the group shows.
//   - The wiring, read from the repository (or from the folder given as the first argument, which the
//     mutants use): the project's icon names in both configurations (the primary, the alternates exactly), each
//     icon's document as a resource and no asset catalog icon set of its name, each document's icon.json and
//     every layer it names, every document in Packaging a choice's, each choice's preview (288 pixels square, 8
//     bits a channel) and no preview of an icon that is not a choice, and Ship for Mac's icon the porthole.
//   swiftc -O iOSClient/AppIconChoice.swift Tests/checks/app-icon/main.swift -o .build/checks/app-icon/check && .build/checks/app-icon/check
import Foundation

typealias C = AppIconChoice

var fails = 0, passes = 0
func check(_ name: String, _ ok: Bool) { if ok { passes += 1; print("ok   \(name)") } else { fails += 1; print("FAIL \(name)") } }

let root = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath
func path(_ p: String) -> String { (root as NSString).appendingPathComponent(p) }
func read(_ p: String) -> String? { try? String(contentsOfFile: path(p), encoding: .utf8) }
func exists(_ p: String) -> Bool { FileManager.default.fileExists(atPath: path(p)) }

// MARK: - The choices

let order: [C] = [.original, .midnight, .northernLights, .redSky, .lagoon, .fog, .violetHour, .lighthouse]
check("eight choices in Settings' order: the porthole, then the themes'", C.allCases == order)
check("a new install shows the porthole (the standard)", C.standard == .original)
check("the porthole is the primary icon, AppIcon: no alternate name, so setAlternateIconName(nil) brings it back",
      C.original.iconName == "AppIcon" && C.original.alternateIconName == nil)
let names: [C: String] = [
    .midnight: "AppIconMidnight", .northernLights: "AppIconNorthernLights", .redSky: "AppIconRedSky", .lagoon: "AppIconLagoon",
    .fog: "AppIconFog", .violetHour: "AppIconVioletHour", .lighthouse: "AppIconLighthouse",
]
for (choice, name) in names.sorted(by: { order.firstIndex(of: $0.key)! < order.firstIndex(of: $1.key)! }) {
    check("\(choice.rawValue) is the alternate \(name)", choice.iconName == name && choice.alternateIconName == name)
}
check("the alternates are exactly the seven, in Settings' order: what the project must list",
      C.alternateIconNames == order.dropFirst().map { names[$0]! })
check("every choice but the standard has an alternate name, and only the standard has none",
      C.allCases.allSatisfy { ($0 == C.standard) == ($0.alternateIconName == nil) })
check("each choice's icon name, previews, id and title its own",
      Set(C.allCases.map(\.iconName)).count == C.allCases.count
      && Set(C.allCases.map(\.previewImageName)).count == C.allCases.count
      && Set(C.allCases.map(\.id)).count == C.allCases.count && Set(C.allCases.map(\.title)).count == C.allCases.count)
check("the previews: the icon's name, then Preview (its Default look)",
      C.allCases.allSatisfy { $0.previewImageName == $0.iconName + "Preview" })
check("the porthole's preview: AppIconPreview", C.original.previewImageName == "AppIconPreview")
check("a choice's id is its raw value (original, midnight, redSky, …)",
      C.original.id == "original" && C.midnight.id == "midnight" && C.redSky.id == "redSky" && C.allCases.allSatisfy { C(rawValue: $0.id) == $0 })
check("no alternate is named as the primary, so no name means two icons", !C.alternateIconNames.contains(C.standard.iconName))
check("no two icon names differ only in case (one folder each on a Mac's disk, which ignores case)",
      Set(C.allCases.map { $0.iconName.lowercased() }).count == C.allCases.count)

// MARK: - The words

let titles: [C: String] = [
    .original: "Open Sea", .midnight: "Midnight", .northernLights: "Northern Lights", .redSky: "Red Sky", .lagoon: "Lagoon",
    .fog: "Harbor Fog", .violetHour: "Violet Hour", .lighthouse: "Lighthouse",
]
check("the titles: \(order.map { titles[$0]! }.joined(separator: ", "))", C.allCases.allSatisfy { $0.title == titles[$0] })
let themes = read("iOSClient/SeaThemes.swift") ?? ""
check("each is called what its theme is called (iOSClient/SeaThemes.swift)", C.allCases.allSatisfy { themes.contains("return \"\($0.title)\"") })
check("VoiceOver: \"Open Sea icon\", \"Midnight icon\"", C.original.spoken == "Open Sea icon" && C.midnight.spoken == "Midnight icon")
check("a tile's hint: what choosing it does; the one set, that it is Ship's icon now",
      C.Copy.hint(selected: false) == "Changes Ship’s icon on the Home Screen to this one." && C.Copy.hint(selected: true) == "Ship’s icon now.")
check("the refusal's words", C.Copy.failed == "Ship’s icon didn’t change. Try again in a moment.")
check("the words use typographic apostrophes, never a straight one",
      ([C.Copy.hint(selected: false), C.Copy.hint(selected: true), C.Copy.failed] + C.allCases.flatMap { [$0.title, $0.spoken] })
        .allSatisfy { !$0.contains("'") })

// MARK: - Which icon shows

check("no alternate name: the porthole", C.current(alternateIconName: nil) == .original)
for choice in C.allCases where choice != C.standard {
    check("\(choice.iconName): \(choice.title)", C.current(alternateIconName: choice.iconName) == choice)
}
for unknown in ["AppIconPride", "AppIcon", "", "appiconmidnight", "AppIconMidnight ", "midnight", "original", "porthole", "AppIconPorthole", "AppIconredSky",
                "AppIconMidnightPreview", "AppIconMidnight2", "AppIconRed", "AppIconRedsky", "AppIconLagoon\n",
                "AppIconClassic", "AppIconCommunity", "AppIconCommunity2", "AppIconWindowsill", "AppIconIPadDesktop", "AppIconLaptopFold",      // Sill's, until 2026-12-22
                "AppIconGlassPhone", "AppIconRetroBlue", "AppIconRetroSunshine", "AppIconHouseplant", "AppIconPointAndTouch"] {
    check("a name this build does not ship (\(unknown.debugDescription)): the porthole, which iOS shows then",
          C.current(alternateIconName: unknown) == .original)
}

// MARK: - What a tap asks

func word(_ n: String?) -> String { n.map { "\"\($0)\"" } ?? "nil" }
for choice in C.allCases {
    check("round trip: \(choice.title)'s own name reads as \(choice.title), and tapping it asks nothing",
          C.current(alternateIconName: choice.alternateIconName) == choice && C.request(choice, from: choice.alternateIconName) == .none)
    for other in C.allCases where other != choice {
        check("\(choice.title) tapped while \(other.title) shows: set \(word(choice.alternateIconName))",
              C.request(choice, from: other.alternateIconName) == .set(choice.alternateIconName))
    }
    let expected: C.Request = choice == C.standard ? .set(nil) : .set(choice.alternateIconName)
    check("\(choice.title) tapped while an unknown name is set: set \(word(choice.alternateIconName))",
          C.request(choice, from: "AppIconPride") == expected)
}
check("Open Sea tapped with no name set: nothing (no call, no alert)", C.request(.original, from: nil) == .none)
check("Midnight tapped with no name set: set \"AppIconMidnight\"", C.request(.midnight, from: nil) == .set("AppIconMidnight"))
check("Open Sea from an unknown name clears it (set nil), though it reads as the porthole already",
      C.current(alternateIconName: "AppIconPride") == .original && C.request(.original, from: "AppIconPride") == .set(nil))

// MARK: - Whether the group shows

check("where iOS can change the icon: shown", C.offered(supportsAlternateIcons: true))
check("where it cannot (no alternate in the bundle, an extension): hidden", !C.offered(supportsAlternateIcons: false))

// MARK: - The wiring

let pbxprojPath = "iOSClient/Sill.xcodeproj/project.pbxproj"
let pbx = read(pbxprojPath) ?? ""
check("the project file reads", !pbx.isEmpty)

/// Every build configuration block (`… = { isa = XCBuildConfiguration; … };`) that names an app icon.
let configs: [String] = {
    var out: [String] = []
    var rest = Substring(pbx)
    while let start = rest.range(of: "isa = XCBuildConfiguration;") {
        let tail = rest[start.upperBound...]
        guard let end = tail.range(of: "\n\t\t};") else { break }
        let block = String(tail[..<end.lowerBound])
        if block.contains("ASSETCATALOG_COMPILER_APPICON_NAME") { out.append(block) }
        rest = tail[end.upperBound...]
    }
    return out
}()
/// A build setting's value in a block: its words, quotes taken off ("A B" or A).
func setting(_ key: String, in block: String) -> [String]? {
    guard let line = block.split(separator: "\n").first(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix(key + " = ") }) else { return nil }
    var value = line.trimmingCharacters(in: .whitespaces).dropFirst(key.count + 3)
    if value.hasSuffix(";") { value = value.dropLast() }
    return value.replacingOccurrences(of: "\"", with: "").split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
}
check("the app target's two configurations (Debug and Release) name its icons", configs.count == 2)
for (i, block) in configs.enumerated() {
    check("configuration \(i + 1): the primary icon is \(C.standard.iconName)",
          setting("ASSETCATALOG_COMPILER_APPICON_NAME", in: block) == [C.standard.iconName])
    check("configuration \(i + 1): the alternates are exactly the choices' seven, in order",
          setting("ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES", in: block) == C.alternateIconNames)
    check("configuration \(i + 1): not every icon set at once (only the named alternates ship)",
          setting("ASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS", in: block) != ["YES"])
}
let resourcesPhase: String = {
    guard let r = pbx.range(of: "isa = PBXResourcesBuildPhase;"), let e = pbx[r.upperBound...].range(of: "};") else { return "" }
    return String(pbx[r.upperBound..<e.lowerBound])
}()

/// A PNG's width, height and bits a channel, from its header (IHDR), or nil.
func pngHeader(_ p: String) -> (width: Int, height: Int, depth: Int)? {
    guard let d = FileManager.default.contents(atPath: path(p)), d.count > 25,
          d.prefix(8) == Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) else { return nil }
    let b = [UInt8](d.prefix(26))
    func be(_ i: Int) -> Int { Int(b[i]) << 24 | Int(b[i + 1]) << 16 | Int(b[i + 2]) << 8 | Int(b[i + 3]) }
    return (be(16), be(20), Int(b[24]))
}

for choice in C.allCases {
    let doc = "Packaging/\(choice.iconName).icon"
    let ref = pbx.split(separator: "\n").first { $0.contains("/* \(choice.iconName).icon */ = {isa = PBXFileReference;") }.map(String.init) ?? ""
    check("\(doc) is in the project as an Icon Composer document at ../\(doc)",
          ref.contains("lastKnownFileType = folder.iconcomposer.icon;") && ref.contains("path = ../\(doc);") && ref.contains("sourceTree = SOURCE_ROOT;"))
    check("\(doc) is one of the app's resources", resourcesPhase.contains("/* \(choice.iconName).icon in Resources */"))
    check("no asset catalog icon set takes \(choice.iconName)'s name from its document",
          !exists("iOSClient/Assets.xcassets/\(choice.iconName).appiconset"))
    let json = (try? Data(contentsOf: URL(fileURLWithPath: path("\(doc)/icon.json"))))
        .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    check("\(doc)/icon.json reads as an Icon Composer document (its groups)", (json?["groups"] as? [[String: Any]])?.isEmpty == false)
    let layers = ((json?["groups"] as? [[String: Any]]) ?? []).flatMap { ($0["layers"] as? [[String: Any]]) ?? [] }
    let images = layers.compactMap { $0["image-name"] as? String }
    check("\(doc): every layer names its picture (\(images.count) of \(layers.count))", !layers.isEmpty && images.count == layers.count)
    for image in images {
        check("\(doc): its layer \(image) is in Assets", exists("\(doc)/Assets/\(image)"))
    }
    let set = "iOSClient/Assets.xcassets/\(choice.previewImageName).imageset"
    let contents = (try? Data(contentsOf: URL(fileURLWithPath: path("\(set)/Contents.json"))))
        .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    let files = ((contents?["images"] as? [[String: Any]]) ?? []).compactMap { $0["filename"] as? String }
    check("\(set): one picture, and it is there", files.count == 1 && files.allSatisfy { exists("\(set)/\($0)") && $0.hasSuffix(".png") })
    let header = files.first.flatMap { pngHeader("\(set)/\($0)") }
    check("\(set): its picture 288 pixels square (96 pt at 3x), 8 bits a channel",
          header.map { $0.width == 288 && $0.height == 288 && $0.depth == 8 } ?? false)
}
let documents = ((try? FileManager.default.contentsOfDirectory(atPath: path("Packaging"))) ?? []).filter { $0.hasSuffix(".icon") }
check("every Icon Composer document in Packaging is a choice's (\(documents.count) of \(C.allCases.count)), none shipped unseen or left behind",
      Set(documents) == Set(C.allCases.map { "\($0.iconName).icon" }))
let previewSets = ((try? FileManager.default.contentsOfDirectory(atPath: path("iOSClient/Assets.xcassets"))) ?? [])
    .filter { $0.hasPrefix("AppIcon") && $0.hasSuffix(".imageset") }
check("every icon preview in the asset catalog is a choice's (\(previewSets.count) of \(C.allCases.count))",
      Set(previewSets) == Set(C.allCases.map { $0.previewImageName + ".imageset" }))
let macInfo = read("Packaging/Info.plist") ?? ""
check("Ship for Mac's icon is the porthole (Packaging/Info.plist's CFBundleIconName is AppIcon)",
      macInfo.range(of: "<key>CFBundleIconName</key>\\s*<string>\(C.standard.iconName)</string>", options: .regularExpression) != nil)
check("Scripts/make-app.sh compiles the porthole's document for Ship for Mac, and no alternate",
      (read("Scripts/make-app.sh") ?? "").contains("[ -d Packaging/\(C.standard.iconName).icon ]")
      && C.alternateIconNames.allSatisfy { !(read("Scripts/make-app.sh") ?? "").contains("doc=\"$PWD/Packaging/\($0).icon\"") })

print("app-icon: \(passes) passed, \(fails) failed")
exit(fails == 0 ? 0 : 1)
