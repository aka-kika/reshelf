import Foundation

var failures = 0
func check(_ name: String, _ ok: Bool) {
    print((ok ? "PASS: " : "FAIL: ") + name)
    if !ok { failures += 1 }
}

func repo(_ name: String, _ tags: [String]) -> ToolProject {
    ToolProject(name: name, githubURL: "https://github.com/test/\(name)", tags: tags)
}

// The panel's repos come sorted by name.
let alpha = repo("alpha", ["swift", "menu-bar"])
let beta = repo("beta", ["SwiftUI", "menubar"])
let gamma = repo("gamma", ["swift", "Menu Bar", "c#"])
let delta = repo("delta", ["python"])
let index = TagSearchIndex([alpha, beta, gamma, delta])

// The typed text as a key.
check("# says tags only", TagSearchIndex.isTagQuery("#swift") && TagSearchIndex.isTagQuery("  #swift"))
check("no # is the plain search", !TagSearchIndex.isTagQuery("swift"))
check("the # goes, spaces and dashes do not count", TagSearchIndex.key(of: "#Menu Bar") == "menubar")
check("only the first # goes", TagSearchIndex.key(of: "#c#") == "c#")
check("# alone has no key", TagSearchIndex.key(of: "#").isEmpty)

// Tags: one per key, most used spelling, how many repos.
let menu = index.tags(matching: "menubar", limit: 5)
check("three spellings are one tag", menu.count == 1 && menu.first?.count == 3)
check("its most used spelling", ["menu-bar", "menubar", "menu bar"].contains(menu.first?.name ?? ""))
let swift = index.tags(matching: "swift", limit: 5)
check("the exact tag first, then the longer one", swift.map(\.key) == ["swift", "swiftui"])
check("counts", swift.first?.count == 2 && swift.last?.count == 1)
check("the limit holds", index.tags(matching: "swift", limit: 1).map(\.key) == ["swift"])
check("no key lists the most used", index.tags(matching: "", limit: 2).first?.key == "menubar")
check("a key no tag has", index.tags(matching: "rust", limit: 5).isEmpty)
check("c# is found by its #", index.tags(matching: "c#", limit: 5).map(\.key) == ["c#"])

// Repos for "#swift": exactly tagged first, then the near ones, else in order.
check("repos with the exact tag first", index.repos(taggedLike: "swift").map(\.name) == ["alpha", "gamma", "beta"])
check("a repo without it is left out", !index.repos(taggedLike: "swift").contains { $0.name == "delta" })
check("no key, no repos", index.repos(taggedLike: "").isEmpty)

// Built again only after a save.
let same = TagSearchIndex.current(index, projects: [], revision: 0)
check("same revision: the index is kept", same.tags(matching: "swift", limit: 5).count == 2)
let fresh = TagSearchIndex.current(index, projects: [delta], revision: 1)
check("a save: built again", fresh.tags(matching: "swift", limit: 5).isEmpty && fresh.revision == 1)

exit(failures == 0 ? 0 : 1)
