import Foundation

// Never the real ~/reshelf/repos (second look 3): any clone-index read in
// this group scans a temporary folder. The argument domain is volatile.
let testCloneRoot = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("reshelf-test-clones-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: testCloneRoot, withIntermediateDirectories: true)
UserDefaults.standard.setVolatileDomain([CloneLocation.storageKey: testCloneRoot.path],
                                        forName: UserDefaults.argumentDomain)

var failures = 0
func check(_ name: String, _ ok: Bool) {
    print((ok ? "PASS: " : "FAIL: ") + name)
    if !ok { failures += 1 }
}

check("C, C++ and C# are three keys",
      SidebarTagKey.key(for: "C") != SidebarTagKey.key(for: "C++")
      && SidebarTagKey.key(for: "C++") != SidebarTagKey.key(for: "C#")
      && SidebarTagKey.key(for: "C") != SidebarTagKey.key(for: "C#"))
check("the letters stay", SidebarTagKey.key(for: "C++") == "c++" && SidebarTagKey.key(for: "C#") == "c#")
check("a hyphen still folds", SidebarTagKey.key(for: "menu-bar") == SidebarTagKey.key(for: "menubar"))

// Review C (F8): the newest repos are the ones the full sort gave, ties too.
do {
    var projects: [ToolProject] = []
    for i in 0..<300 {
        let p = ToolProject(name: "r\(i)", githubURL: "https://github.com/o/r\(i)")
        p.addedDate = Date(timeIntervalSince1970: Double((i * 37) % 50))   // many equal dates
        projects.append(p)
    }
    let old = projects.sorted(by: { $0.addedDate > $1.addedDate }).prefix(40).map(\.name)
    check("newest 40 equal the sorted prefix, ties in list order", NewestRepos.prefix(projects, 40).map(\.name) == Array(old))
    check("fewer repos than asked", NewestRepos.prefix(Array(projects.prefix(3)), 40).count == 3)
}

// Review C (M5): the search panel's index finds what matchesSearch finds.
do {
    var projects: [ToolProject] = []
    let words = ["Swift", "MCP server", "Ünïcode Café", "notes app", "CLI", "agent", "Local-First"]
    for i in 0..<200 {
        let p = ToolProject(name: "Repo \(words[i % 7]) \(i)", shortDescription: words[(i + 1) % 7],
                            githubURL: "https://github.com/Owner\(i % 9)/r\(i)", category: words[(i + 2) % 7])
        p.tags = [words[(i + 3) % 7], "tag\(i % 5)"]
        p.useCases = i % 4 == 0 ? ["Find leftovers"] : []
        p.notes = i % 3 == 0 ? "My NOTE \(i)" : ""
        p.personalNote = i % 5 == 0 ? "why: CAFÉ" : ""
        p.longDescription = i % 6 == 0 ? "A long text about servers" : ""
        p.websiteURL = i % 8 == 0 ? "https://example.com/page" : ""
        projects.append(p)
    }
    let index = CatalogSearchIndex(projects)
    let queries = ["swift", "SWIFT", "café", "Ünï", "owner3", "tag4", "leftovers", "note 3", "example.com",
                   "servers", "zzz", "r1", "-first", "notes appmcp"]
    // Second look 5: a save while the panel is open (Refresh Info) makes
    // the index stale; the next key press builds it again.
    let built = CatalogSearchIndex.current(nil, projects: projects, revision: 7)
    projects[0].shortDescription = "freshly refreshed words"
    check("no save since: the same index (no new text yet)",
          CatalogSearchIndex.current(built, projects: projects, revision: 7).matches("freshly refreshed").isEmpty)
    check("after a save: built again, the new text is found",
          CatalogSearchIndex.current(built, projects: projects, revision: 8).matches("freshly refreshed").map(\.name) == [projects[0].name])
    projects[0].shortDescription = words[1]
    check("the search index finds what matchesSearch finds", queries.allSatisfy { q in
        index.matches(q).map(\.name) == projects.filter { $0.matchesSearch(q.lowercased()) }.map(\.name)
    })
}

if failures > 0 { print("\(failures) failed"); exit(1) }
print("TagKey: all passed")
