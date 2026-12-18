import Foundation
import SwiftData

// Writes a real SwiftData catalog (the same tables the app writes) for the
// shelf.py fits test. Usage: make-store <path to catalog.store>
let url = URL(fileURLWithPath: CommandLine.arguments[1])
let schema = Schema([ToolProject.self, CatalogFolder.self, MyRepo.self, RepoFit.self])
let container = try! ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
let ctx = ModelContext(container)
for (name, link, shelf, license) in [
    ("Mole", "https://github.com/tw93/Mole", ProjectStatus.topShelf, "GPL-3.0"),
    ("uninstally", "https://github.com/x/uninstally", .collector, "MIT"),
    ("gone", "https://github.com/x/gone", .yardSale, "MIT"),
    ("hiddenone", "https://github.com/x/hiddenone", .collector, "MIT"),
] {
    let project = ToolProject(name: name, shortDescription: "\(name) desc", githubURL: link,
                              category: "macOS", status: shelf, license: license)
    // Round 3: the UI mark and Reshelfed in.
    if name == "Mole" {
        project.likesUI = true
        // Her own words (Why I Saved This), two lines: find and fits print them on one.
        project.personalNote = "Kept for the\ncleanup ideas"
    }
    if name == "uninstally" { project.usedIn = ["Sipple"] }
    ctx.insert(project)
}
ctx.insert(ToolProject(name: "nolicense", githubURL: "https://github.com/x/nolicense", category: "CLI",
                       status: .collector, license: ""))
// A non-commercial, no-derivatives license: limited use, never recorded as used.
ctx.insert(ToolProject(name: "ncrepo", githubURL: "https://github.com/x/ncrepo", category: "CLI",
                       status: .collector, license: "CC-BY-NC-ND-4.0"))
// A license name reshelf does not know: no clear license, by the rule.
ctx.insert(ToolProject(name: "oddlicense", githubURL: "https://github.com/x/oddlicense", category: "CLI",
                       status: .collector, license: "Custom-Thing-1.0"))
let sipple = MyRepo(fullName: "kika/Sipple", githubURL: "https://github.com/kika/Sipple", summary: "Scores Mac apps", sortIndex: 0)
sipple.lastRunAt = Date(timeIntervalSince1970: 1_762_790_400)
sipple.lastRunNote = "GitHub's limit was reached: 3 repos used saved info."
sipple.language = "Swift"
ctx.insert(sipple)
// A fit with no clear license: never shown (Kika, 29 Nov).
ctx.insert(RepoFit(myRepoID: sipple.id, repoKey: "x/nolicense", rank: 8, why: "no license one", isNew: false, isHidden: false))
let fresh = MyRepo(fullName: "kika/Karvel", githubURL: "https://github.com/kika/Karvel", sortIndex: 1)
ctx.insert(fresh)
let mocker = MyRepo(fullName: "kika/Mocker", githubURL: "https://github.com/kika/Mocker", sortIndex: 2)
mocker.lastRunAt = Date(timeIntervalSince1970: 1_762_790_400)
mocker.fitSettingsJSON = #"{"filters":{"hideStrongCopyleft":true},"limit":10}"#
ctx.insert(mocker)
ctx.insert(RepoFit(myRepoID: mocker.id, repoKey: "tw93/mole", rank: 0, why: "gpl one", isNew: false, isHidden: false))
ctx.insert(RepoFit(myRepoID: mocker.id, repoKey: "x/uninstally", rank: 1, why: "mit one", isNew: false, isHidden: false,
                   isPinned: true))
ctx.insert(RepoFit(myRepoID: mocker.id, repoKey: "x/hiddenone", rank: 2, why: "pushed off", isNew: false, isHidden: false,
                   isBumped: true))
for (key, rank, why, new, hidden) in [
    ("x/uninstally", 0, "Dry run before removing", true, false),
    ("tw93/mole", 1, "Finds leftover files after an uninstall", false, false),
    ("x/gone", 2, "moved to Yard Sale after the run", false, false),
    ("x/hiddenone", 3, "hidden by her", false, true),
    ("x/deleted", 4, "row deleted from the catalog", false, false),
] {
    ctx.insert(RepoFit(myRepoID: sipple.id, repoKey: key, rank: rank, why: why, isNew: new, isHidden: hidden))
}
try! ctx.save()
