import Foundation
// Prints "name<TAB>group" for every line of names.txt, the app's way.
let path = CommandLine.arguments[1]
for name in try! String(contentsOfFile: path, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false).dropLast() {
    let n = String(name)
    let g: String
    switch LicenseGroup.of(n) {
    case .permissive: g = "permissive"
    case .shareAlike: g = "share-alike"
    case .limitedUse: g = "limited use"
    case .noClearLicense: g = "no clear license"
    }
    print("\(n)\t\(g)")
}
