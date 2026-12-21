import Foundation

var failures = 0
func check(_ name: String, _ ok: Bool) {
    print((ok ? "PASS: " : "FAIL: ") + name)
    if !ok { failures += 1 }
}

func repo(_ name: String, ui: Bool = false) -> ToolProject {
    let p = ToolProject(name: name, githubURL: "https://github.com/o/\(name)")
    p.likesUI = ui
    return p
}

let projects = [repo("a"), repo("b", ui: true), repo("c"), repo("d", ui: true), repo("e"), repo("nolang", ui: true),
                ToolProject(name: "nolink")]
let facts: [String: RepoFacts] = [
    "o/a": RepoFacts(language: "Swift"), "o/b": RepoFacts(language: "Swift"), "o/c": RepoFacts(language: "swift"),
    "o/d": RepoFacts(language: "TypeScript"), "o/e": RepoFacts(language: "Rust"),
]

let counts = ListFilter.counts(projects, facts: facts)
check("languages counted, most first, case folded", counts.map(\.name) == ["Swift", "Rust", "TypeScript"]
      && counts.first?.count == 3)
check("the picked spelling is kept for the tick", ListFilter.counts(projects, facts: facts, keeping: "swift").first?.name == "swift")
check("unknown language not listed", !counts.contains { $0.name.isEmpty })
let kept = ListFilter.counts(projects, facts: facts, keeping: "Go")
check("the picked language stays in the menu with 0", kept.last?.name == "Go" && kept.last?.count == 0)


// License, like Language (21 Dec): by the name the list shows.
do {
    let mit = repo("lm"); mit.license = "MIT"
    let gpl = repo("lg", ui: true); gpl.license = "GPL-3.0"
    let none = repo("ln"); none.license = ""
    let mit2 = repo("lm2", ui: true); mit2.license = "MIT"
    let rows = [mit, gpl, none, mit2]
    let all = ListFilter().evaluate(rows, facts: [:])
    check("licenses counted by shown name, most first", all.licenses.map(\.name) == ["MIT", "GPL-3.0", "No license"]
          && all.licenses.first?.count == 2)
    let onlyMIT = ListFilter(license: "MIT").evaluate(rows, facts: [:])
    check("a license keeps only its repos", onlyMIT.visible.map(\.name) == ["lm", "lm2"])
    check("no license matches by its shown name", ListFilter(license: "No license").evaluate(rows, facts: [:]).visible.map(\.name) == ["ln"])
    let mitUI = ListFilter(uiOnly: true, license: "MIT").evaluate(rows, facts: [:])
    check("license and UI Only together", mitUI.visible.map(\.name) == ["lm2"] && mitUI.uiCount == 1)
    check("license counts follow UI Only", ListFilter(uiOnly: true).evaluate(rows, facts: [:]).licenses.map(\.count).reduce(0, +) == 2)
    check("the picked license stays with 0", ListFilter(license: "BSD-3-Clause").evaluate(rows, facts: [:]).licenses.contains { $0.name == "BSD-3-Clause" && $0.count == 0 })
    check("keeps matches evaluate", ListFilter(license: "GPL-3.0").keeps(gpl, facts: [:]) && !ListFilter(license: "GPL-3.0").keeps(mit, facts: [:]))
    check("title names the license", ListFilter(language: "Swift", uiOnly: true, license: "MIT").title == "Swift · MIT · UI")
}

check("no filter keeps every row", ListFilter().evaluate(projects, facts: facts).visible.count == projects.count)
check("Swift (any case)", ListFilter(language: "SWIFT").evaluate(projects, facts: facts).visible.map(\.name) == ["a", "b", "c"])
check("UI only", ListFilter(uiOnly: true).evaluate(projects, facts: facts).visible.map(\.name) == ["b", "d", "nolang"])
check("both", ListFilter(language: "Swift", uiOnly: true).evaluate(projects, facts: facts).visible.map(\.name) == ["b"])
check("title", ListFilter(language: "Swift", uiOnly: true).title == "Swift · UI" && ListFilter(uiOnly: true).title == "UI")
check("active only when set", !ListFilter().isActive && ListFilter(language: "Go").isActive)

// Review: one pass gives the same answers as the separate ones.
let one = ListFilter(language: "Swift", uiOnly: true).evaluate(projects, facts: facts)
check("one pass: visible", one.visible.map(\.name) == ["b"])
check("one pass: languages among UI-marked repos", one.languages.map(\.name) == ["Swift", "TypeScript"]
      && one.languages.first?.count == 1)
check("one pass: UI count among Swift repos", one.uiCount == 1)
let plain = ListFilter().evaluate(projects, facts: facts)
check("one pass, no filter: same as counts", plain.languages.map(\.name) == counts.map(\.name)
      && plain.uiCount == 3 && plain.visible.count == projects.count)

// One repo: does the filter let it through? (a jump clears one that hides it)
check("no filter keeps every repo", projects.allSatisfy { ListFilter().keeps($0, facts: facts) })
check("Swift keeps a swift repo, any case", ListFilter(language: "Swift").keeps(projects[2], facts: facts))
check("Swift hides a Rust repo", !ListFilter(language: "Swift").keeps(projects[4], facts: facts))
check("UI Only hides an unmarked repo", !ListFilter(uiOnly: true).keeps(projects[0], facts: facts))
check("UI Only keeps a marked repo", ListFilter(uiOnly: true).keeps(projects[1], facts: facts))
check("Swift + UI hides a marked TypeScript repo",
      !ListFilter(language: "Swift", uiOnly: true).keeps(projects[3], facts: facts))

exit(failures == 0 ? 0 : 1)
