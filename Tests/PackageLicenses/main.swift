import Foundation

// Every package the app is built with has its license text in the app, whole.
var failed = false
func check(_ name: String, _ ok: Bool) { print(ok ? "ok   \(name)" : "FAIL \(name)"); if !ok { failed = true } }

let repo = URL(fileURLWithPath: CommandLine.arguments[1])
let folder = repo.appendingPathComponent("extras/licenses")
struct Pins: Decodable { struct Pin: Decodable { let identity: String }; let pins: [Pin] }
let resolved = repo.appendingPathComponent("OpenSourceShelf.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved")
let pins = try JSONDecoder().decode(Pins.self, from: Data(contentsOf: resolved)).pins
let listed = PackageLicense.all.compactMap(\.file)
check("the project lists its packages", !pins.isEmpty)
for pin in pins {
    let name = pin.identity.replacingOccurrences(of: ".swift", with: "")
    check("\(pin.identity) is in Acknowledgements", listed.contains { $0.lowercased() == name })
}
for file in listed {
    let raw = (try? String(contentsOf: folder.appendingPathComponent(file + ".txt"), encoding: .utf8)) ?? ""
    check("\(file): the license text is there", raw.contains("Copyright") && raw.contains("Permission is hereby granted"))
    let words = { (t: String) in t.split(whereSeparator: \.isWhitespace).map(String.init) }
    check("\(file): shown with every word", words(PackageLicense.unwrapped(raw)) == words(raw))
    // The package's own file, when the build has fetched it.
    for build in ["DerivedDataDist", "DerivedData"] {
        for checkout in [file, file + ".swift"] {
            let own = repo.appendingPathComponent(".build/\(build)/SourcePackages/checkouts/\(checkout)/LICENSE")
            if let text = try? String(contentsOf: own, encoding: .utf8) {
                check("\(file): same as the package's own (\(build))", text == raw)
            }
        }
    }
}
let project = try String(contentsOf: repo.appendingPathComponent("OpenSourceShelf.xcodeproj/project.pbxproj"), encoding: .utf8)
check("the licenses folder goes into the app", project.contains("/* licenses in Resources */,") && project.contains("path = \"extras/licenses\";"))
exit(failed ? 1 : 0)
