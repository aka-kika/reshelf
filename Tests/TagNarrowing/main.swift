import Foundation

var failures = 0
func check(_ name: String, _ ok: Bool) {
    if !ok { failures += 1; print("FAIL: \(name)") }
}

// Keeping: every picked tag, by key ("menu-bar" is "menubar").
let repo = ["Swift", "menu-bar", "markdown"]
check("no picked tag keeps every repo", TagNarrowing.keeps(repo, picked: []))
check("one picked tag", TagNarrowing.keeps(repo, picked: ["swift"]))
check("two picked tags, both there", TagNarrowing.keeps(repo, picked: ["swift", "menubar"]))
check("two picked tags, one missing", !TagNarrowing.keeps(repo, picked: ["swift", "cli"]))

// Suggestions: most repos first, not picked, and only tags that narrow.
let shown: [[String]] = [
    ["swift", "macos", "menu-bar", "awesome"],
    ["swift", "macos", "menubar"],
    ["swift", "macos", "cli"],
    ["swift", "markdown"],
]
let noise: (String) -> Bool = { $0 != "awesome" }
let offers = TagNarrowing.suggestions(shown, picked: ["swift"], isUseful: noise)
check("the picked tag is not offered", !offers.contains { $0.tag.key == "swift" })
check("most repos first: macos (3), then menu bar (2)",
      offers.map(\.tag.key).prefix(2) == ["macos", "menubar"])
check("the counts", offers.first?.count == 3 && offers.dropFirst().first?.count == 2)
check("noise is not offered", !offers.contains { $0.tag.key == "awesome" })
check("one key, its most used spelling", offers.first { $0.tag.key == "menubar" }.map { ["menu-bar", "menubar"].contains($0.tag.name) } == true)
let everyRepo = TagNarrowing.suggestions([["swift", "ios"], ["swift", "ios", "cli"]], picked: ["swift"])
check("a tag every shown repo has narrows nothing, so it is not offered", !everyRepo.contains { $0.tag.key == "ios" })
check("one shown repo: nothing to offer", TagNarrowing.suggestions([["swift", "cli"]], picked: ["swift"]).isEmpty)
check("at most the limit", TagNarrowing.suggestions((0..<20).map { ["a\($0)", "b"] }, picked: [], limit: 8).count == 8)

// Adding by hand: GitHub's spelling, no doubles, commas start another tag.
check("lower case, a space becomes a hyphen",
      TagNarrowing.adding("  Menu Bar ", to: ["swift"]) == ["swift", "menu-bar"])
check("a tag already there by key adds nothing", TagNarrowing.adding("menubar", to: ["menu-bar"]) == nil)
check("empty adds nothing", TagNarrowing.adding("   ", to: ["swift"]) == nil)
check("commas add several, skipping doubles",
      TagNarrowing.adding("cli, Swift, notes", to: ["swift"]) == ["swift", "cli", "notes"])

// Removing: every spelling of the key goes, the rest stay in order.
check("remove by key", TagNarrowing.removing("menubar", from: ["swift", "menu-bar", "cli", "MenuBar"]) == ["swift", "cli"])

if failures == 0 { print("TagNarrowing: all passed") } else { exit(1) }
