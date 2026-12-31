import Foundation
import SwiftData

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

let backups = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try? FileManager.default.removeItem(at: backups)
CatalogBackupService.backupsDirectoryOverride = backups

@MainActor
func makeContext() throws -> ModelContext {
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = try ModelContainer(for: ToolProject.self, CatalogFolder.self, MyRepo.self, RepoFit.self,
                                       configurations: config)
    return ModelContext(container)
}

@MainActor
func run() async throws {
    // 1. Her repo list: forks and archived ones left out; a user name is
    //    needed without a token, and an odd one is refused before any call.
    FakeGitHub.pages["/users/kika/repos?type=owner&sort=pushed&per_page=100&page=1"] = .body("""
    [{"full_name":"kika/Sipple","description":"Scores Mac apps","html_url":"https://github.com/kika/Sipple","private":false,"fork":false,"archived":false,"pushed_at":"2026-11-01T00:00:00Z","topics":["macos"]},
     {"full_name":"kika/forked","description":null,"html_url":"https://github.com/kika/forked","private":false,"fork":true,"archived":false,"pushed_at":null,"topics":[]},
     {"full_name":"kika/old","description":null,"html_url":"https://github.com/kika/old","private":false,"fork":false,"archived":true,"pushed_at":null}]
    """)
    let list = try await ProjectFitsGitHub.ownRepos(user: "kika", useToken: false)
    let mine = list.repos
    check("a short list did not stop at the limit", !list.stoppedAtLimit)
    check("own repos without forks and archived", mine.map(\.fullName) == ["kika/Sipple"])
    check("private flag read", mine.first?.isPrivate == false)
    var refused = false
    do { _ = try await ProjectFitsGitHub.ownRepos(user: "../etc", useToken: false) } catch { refused = true }
    check("odd user name refused", refused)

    // 2. A shelf, with her own repo and a Yard Sale repo on it.
    let ctx = try makeContext()
    let rows = [
        ToolProject(name: "Mole", shortDescription: "Clean and uninstall Mac apps, find leftover files",
                    githubURL: "https://github.com/tw93/Mole", status: .topShelf, license: "GPL-3.0"),
        ToolProject(name: "uninstally", shortDescription: "Native uninstaller that removes app leftovers",
                    githubURL: "https://github.com/x/uninstally", status: .collector, license: "MIT"),
        ToolProject(name: "notes", shortDescription: "Markdown notes", githubURL: "https://github.com/x/notes",
                    status: .topShelf, license: "MIT"),
        ToolProject(name: "gone", shortDescription: "Uninstall leftovers cleaner app remover",
                    githubURL: "https://github.com/x/gone", status: .yardSale, license: "MIT"),
        ToolProject(name: "Sipple", shortDescription: "Scores Mac apps and uninstalls leftovers",
                    githubURL: "https://github.com/kika/Sipple", status: .collector, license: "MIT"),
    ]
    rows.forEach(ctx.insert)
    try ctx.save()
    let inputs = ProjectFitsRunner.candidateInputs(in: ctx, excluding: "kika/sipple")
    let keys = Set(inputs.map(\.key))
    check("Yard Sale left out", !keys.contains("x/gone"))
    check("her own repo left out", !keys.contains("kika/sipple"))
    check("Top Shelf and Collector in", keys == ["tw93/mole", "x/uninstally", "x/notes"])

    // 3. A run: her README live, shelf READMEs live for the shortlist.
    FakeGitHub.pages["/repos/kika/sipple/readme"] = .body("""
    # Sipple
    Uninstall Mac apps cleanly: finds leftover preference files, caches and launch agents.
    """)
    FakeGitHub.pages["/repos/tw93/mole/readme"] = .body("Mole cleans caches and leftover preference files of removed apps.")
    FakeGitHub.pages["/repos/x/uninstally/readme"] = .rateLimited
    var steps: [String] = []
    let outcome = try await ProjectFitsRunner.findFits(fullName: "kika/Sipple", summary: "Scores Mac apps",
                                                       inputs: inputs, hidden: []) { steps.append($0.step) }
    let found = outcome.fits.map(\.key)
    check("fits found, unrelated left out", found.contains("tw93/mole") && !found.contains("x/notes"))
    check("every fit has a score", outcome.fits.allSatisfy { (outcome.scores[$0.key] ?? 0) > 0 })
    check("her text kept for other runs", outcome.projectText.contains("leftover preference files"))
    check("every fit has a why line", outcome.fits.allSatisfy { !$0.why.isEmpty })
    check("rate limit is said, saved info used", outcome.note.contains("limit"))
    check("progress reported", steps.contains("Reading READMEs"))
    check("her README was read", FakeGitHub.requested.contains("/repos/kika/sipple/readme"))

    // 3b. Her other repos: a README not read before is read once and handed
    //     back to save; a failed read is not saved (asked again next run).
    FakeGitHub.pages["/repos/kika/karvel/readme"] = .body("Image library with tags")
    FakeGitHub.pages["/repos/kika/mcpock/readme"] = .rateLimited
    let otherA = UUID(), otherB = UUID(), otherC = UUID()
    let withOthers = try await ProjectFitsRunner.findFits(
        fullName: "kika/Sipple", summary: "", inputs: inputs, hidden: [],
        others: [.init(id: otherA, fullName: "kika/Karvel", text: "Karvel", needsReadme: true),
                 .init(id: otherB, fullName: "kika/mcpock", text: "mcpock", needsReadme: true),
                 .init(id: otherC, fullName: "kika/Localpen", text: "saved text", needsReadme: false)],
        limit: 10) { _ in }
    check("other repo's README read and handed back", withOthers.otherTexts[otherA]?.contains("Image library") == true)
    check("failed read not saved", withOthers.otherTexts[otherB] == nil)
    check("saved text not read again", withOthers.otherTexts[otherC] == nil
          && !FakeGitHub.requested.contains("/repos/kika/localpen/readme"))

    // 3c. New Fits with nothing new: the saved list stands, no calls.
    FakeGitHub.requested = []
    let saved = outcome.fits.map { FitIncremental.Saved(key: $0.key, why: $0.why, score: outcome.scores[$0.key] ?? 0,
                                                        isTopShelf: $0.key == "tw93/mole") }
    let nothingNew = try await ProjectFitsRunner.findFits(
        fullName: "kika/Sipple", summary: "", inputs: inputs, hidden: [],
        incremental: .init(projectText: outcome.projectText, changed: [], saved: saved)) { _ in }
    check("nothing new: no GitHub calls", FakeGitHub.requested.isEmpty)
    check("nothing new: same list, said so", nothingNew.fits.map(\.key) == outcome.fits.map(\.key)
          && nothingNew.note.contains("Nothing new"))

    // 3d. One new repo: only its README is read, it joins the list by score,
    //     and the saved why lines stay.
    let newRow = ToolProject(name: "AppCleaner", shortDescription: "Uninstaller that finds leftover preference files and caches",
                             githubURL: "https://github.com/x/appcleaner", status: .collector, license: "MIT")
    ctx.insert(newRow)
    try ctx.save()
    let inputs2 = ProjectFitsRunner.candidateInputs(in: ctx, excluding: "kika/sipple")
    FakeGitHub.pages["/repos/x/appcleaner/readme"] = .body("Removes apps and their leftover launch agents and caches.")
    FakeGitHub.requested = []
    let oneNew = try await ProjectFitsRunner.findFits(
        fullName: "kika/Sipple", summary: "", inputs: inputs2, hidden: [],
        incremental: .init(projectText: outcome.projectText, changed: ["x/appcleaner"], saved: saved)) { _ in }
    check("one new: only its README read", FakeGitHub.requested == ["/repos/x/appcleaner/readme"])
    check("one new: it joins the list", oneNew.fits.map(\.key).contains("x/appcleaner"))
    check("one new: saved fits keep their why", oneNew.fits.first { $0.key == "tw93/mole" }?.why
          == outcome.fits.first { $0.key == "tw93/mole" }?.why)
    check("one new: said how many were looked at", oneNew.note.contains("1 repo new or changed"))

    // 3e. A saved why line that names her own feature as the shelf repo's
    //     (31 Dec) is written again on the next New Fits; the others stay.
    let herOwn = "Uninstall Mac apps cleanly: finds leftover preference files, caches and launch agents."
    let mixed = saved.map { FitIncremental.Saved(key: $0.key, why: $0.key == "tw93/mole" ? herOwn : "Kept line",
                                                 score: $0.score, isTopShelf: $0.isTopShelf) }
    let healed = try await ProjectFitsRunner.findFits(
        fullName: "kika/Sipple", summary: "", inputs: inputs2, hidden: [],
        incremental: .init(projectText: outcome.projectText, changed: ["x/appcleaner"], saved: mixed)) { _ in }
    let mole = healed.fits.first { $0.key == "tw93/mole" }?.why ?? ""
    check("a saved line with her own feature is written again", !mole.isEmpty && mole != herOwn)
    check("the other saved lines stay", healed.fits.filter { $0.key != "tw93/mole" && $0.key != "x/appcleaner" }
        .allSatisfy { $0.why == "Kept line" })
    ctx.delete(newRow)
    try ctx.save()

    // 3e. Settings > Fits filters at run time: a GPL repo, another language.
    let gplOff = try await ProjectFitsRunner.findFits(fullName: "kika/Sipple", summary: "", inputs: inputs, hidden: [],
                                                      filters: FitFilters(hideStrongCopyleft: true)) { _ in }
    check("filter: GPL repo left out of the run (it fits without the filter)",
          !gplOff.fits.map(\.key).contains("tw93/mole") && found.contains("tw93/mole"))
    var withLanguage = inputs
    for i in withLanguage.indices {
        withLanguage[i].facts = RepoFacts(language: withLanguage[i].key == "tw93/mole" ? "Shell" : "Swift")
    }
    let swiftOnly = try await ProjectFitsRunner.findFits(fullName: "kika/Sipple", summary: "", inputs: withLanguage,
                                                         hidden: [], filters: FitFilters(sameLanguage: true),
                                                         projectLanguage: "Swift") { _ in }
    check("filter: other language left out", !swiftOnly.fits.map(\.key).contains("tw93/mole"))

    // 4. Hidden ones are never picked again.
    let again = try await ProjectFitsRunner.findFits(fullName: "kika/Sipple", summary: "", inputs: inputs,
                                                     hidden: ["tw93/mole"]) { _ in }
    check("hidden fit not picked", !again.fits.map(\.key).contains("tw93/mole"))

    // 5. A repo with nothing to match says so.
    FakeGitHub.pages["/repos/kika/empty/readme"] = .notFound
    var said = ""
    do {
        _ = try await ProjectFitsRunner.findFits(fullName: "kika/empty", summary: "", inputs: inputs,
                                                 hidden: []) { _ in }
    } catch { said = error.localizedDescription }
    check("no README and no description: says so", said.contains("no README"))

    // 6. The whole run through the shared runner saves the list with its time.
    let added = ProjectFitsService.add([("kika/Sipple", "https://github.com/kika/Sipple", "Scores Mac apps")], in: ctx)
    await ProjectFitsRunner.shared.run(added[0].id, mode: .newOnly, in: ctx)
    check("run saved (New Fits on a never-run repo checks all)", added[0].lastRunAt != nil
          && ProjectFitsService.fits(for: added[0].id, in: ctx).contains { $0.repoKey == "tw93/mole" })
    check("run saved its signature and text", added[0].runSignature == FitScorer.runSignature(limit: ProjectFitsRunner.limit)
          && !added[0].matchText.isEmpty)
    FakeGitHub.requested = []
    await ProjectFitsRunner.shared.run(added[0].id, mode: .newOnly, in: ctx)
    check("New Fits right after: no GitHub calls", FakeGitHub.requested.isEmpty
          && added[0].lastRunNote.contains("Nothing new"))
    check("runner idle afterwards", !ProjectFitsRunner.shared.isRunning(added[0].id))

    // 6b. A repo's own filter is used by its run (GPL hidden for it only),
    //     and New Fits / Analyze All Fits for all repos runs each in turn.
    ProjectFitsService.setOwnSettings(FitSettings(filters: FitFilters(hideStrongCopyleft: true), limit: 10),
                                      for: added[0].id, in: ctx)
    await ProjectFitsRunner.shared.run(added[0].id, mode: .all, in: ctx)
    check("own filter used by the run", !ProjectFitsService.fits(for: added[0].id, in: ctx)
          .contains { $0.repoKey == "tw93/mole" && !$0.isHidden })
    check("own filter in the run signature", added[0].runSignature.contains("no-gpl")
          && added[0].runSignature.contains("limit 10"))
    ProjectFitsService.setOwnSettings(nil, for: added[0].id, in: ctx)
    let second = ProjectFitsService.add([("kika/Karvel", "https://github.com/kika/Karvel", "Image library")], in: ctx)
    FakeGitHub.pages["/repos/kika/karvel/readme"] = .body("Image library with tags, uninstall leftover caches")
    let before = added[0].lastRunAt
    FakeGitHub.requested = []
    await ProjectFitsRunner.shared.runAll([added[0].id, second[0].id], mode: .all, in: ctx)
    check("all repos: each ran", second[0].lastRunAt != nil && added[0].lastRunAt != before)
    check("d135: a batch reads each shelf README once",
          FakeGitHub.requested.filter { $0 == "/repos/tw93/mole/readme" }.count == 1)
    check("all repos: progress cleared afterwards", ProjectFitsRunner.shared.batch == nil)
    ProjectFitsService.remove(second[0], in: ctx)

    // 6b2. 7daa: Stop after adding several repos stops the ones still waiting.
    let three = ProjectFitsService.add([("kika/One", "https://github.com/kika/One", "Uninstall leftover caches"),
                                        ("kika/Two", "https://github.com/kika/Two", "Uninstall leftover caches")],
                                       in: ctx)
    ProjectFitsRunner.shared.run(three.map(\.id), in: ctx)
    ProjectFitsRunner.shared.stop(three[0].id)
    await ProjectFitsRunner.shared.waitForQueue()
    check("7daa: Stop on the first added repo stops the rest", three.allSatisfy { $0.lastRunAt == nil })
    ProjectFitsRunner.shared.run(three.map(\.id), in: ctx)
    await ProjectFitsRunner.shared.waitForQueue()
    check("7daa: without Stop each added repo runs", three.allSatisfy { $0.lastRunAt != nil })

    // Review 21 Dec: Stop while GitHub is still answering shows no error.
    let stall = ProjectFitsService.add([("kika/Stall", "https://github.com/kika/Stall", "")], in: ctx)
    FakeGitHub.pages["/repos/kika/stall/readme"] = .stallUntilStopped
    ProjectFitsRunner.shared.run(stall.map(\.id), in: ctx)
    var waited = 0
    while !FakeGitHub.requested.contains("/repos/kika/stall/readme"), waited < 2000 {
        try? await Task.sleep(nanoseconds: 1_000_000); waited += 1
    }
    check("the run is reading her README when Stop comes",
          FakeGitHub.requested.contains("/repos/kika/stall/readme"))
    ProjectFitsRunner.shared.stop(stall[0].id)
    await ProjectFitsRunner.shared.waitForQueue()
    // The queue lets go first; the run itself ends a moment later.
    waited = 0
    while ProjectFitsRunner.shared.isRunning(stall[0].id), waited < 2000 {
        try? await Task.sleep(nanoseconds: 1_000_000); waited += 1
    }
    check("the stopped run has ended", !ProjectFitsRunner.shared.isRunning(stall[0].id))
    check("Stop during a GitHub read shows no error", ProjectFitsRunner.shared.failure[stall[0].id] == nil
          && stall[0].lastRunAt == nil)
    ProjectFitsService.remove(stall[0], in: ctx)

    // 7daa: Remove from Sidebar removes nothing when its backup fails.
    let realBackups = CatalogBackupService.backupsDirectoryOverride
    let blocker = backups.appendingPathComponent("not-a-folder")
    try? FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
    try Data("x".utf8).write(to: blocker)
    CatalogBackupService.backupsDirectoryOverride = blocker
    check("7daa: a failed backup keeps the repo", !ProjectFitsService.removeWithBackup(three[0], in: ctx)
          && ProjectFitsService.repo(three[0].id, in: ctx) != nil)
    CatalogBackupService.backupsDirectoryOverride = realBackups
    let oneID = three[0].id
    check("7daa: with a backup the repo goes", ProjectFitsService.removeWithBackup(three[0], in: ctx)
          && ProjectFitsService.repo(oneID, in: ctx) == nil
          && CatalogBackupService.snapshotURLs().contains {
              CatalogBackupService.reason(in: $0) == "Before removing One from My Repos" })
    ProjectFitsService.remove(three[1], in: ctx)

    // 6c. A run whose limit pushes a saved fit off says so (made room), and
    //      the list shows it under the fits, not in them.
    let savedTwo = [FitIncremental.Saved(key: "tw93/mole", why: "saved mole", score: 0.2, isTopShelf: true),
                    FitIncremental.Saved(key: "x/notes", why: "kept", score: 0.001, isTopShelf: true, isPinned: true)]
    let squeezed = try await ProjectFitsRunner.findFits(fullName: "kika/Sipple", summary: "", inputs: inputs, hidden: [],
                                                        limit: 1, saved: savedTwo) { _ in }
    check("a kept fit keeps its place through Analyze All Fits", squeezed.fits.map(\.key) == ["x/notes"]
          && squeezed.pinned == ["x/notes"])
    check("the saved fit that lost its place made room", squeezed.madeRoom.map(\.key) == ["tw93/mole"])

    // 6d. b493: Analyze All Fits keeps the saved why lines; only a fit new
    //     on the list gets one written.
    let savedWhyLine = [FitIncremental.Saved(key: "tw93/mole", why: "Her own words about Mole", score: 0.2,
                                             isTopShelf: true)]
    let fullAgain = try await ProjectFitsRunner.findFits(fullName: "kika/Sipple", summary: "", inputs: inputs,
                                                         hidden: [], limit: 10, saved: savedWhyLine) { _ in }
    check("b493: a full run keeps a saved why line",
          fullAgain.fits.first { $0.key == "tw93/mole" }?.why == "Her own words about Mole")
    check("b493: a fit new on the list still gets a why line",
          fullAgain.fits.filter { $0.key != "tw93/mole" }.allSatisfy { !$0.why.isEmpty })

    // 7. The list for one of her repos: Top Shelf heading first, new dot,
    //    hidden left out but counted, search narrows, a shelf move regroups.
    let sipple = added[0]
    ProjectFitsService.applyRun(repoID: sipple.id, found: [("x/uninstally", "removes leftovers"),
                                                         ("tw93/mole", "cleans caches"),
                                                         ("x/notes", "notes")], note: "", in: ctx)
    ProjectFitsService.setHidden(true, repoKey: "x/notes", repoID: sipple.id, in: ctx)
    let all = (try? ctx.fetch(FetchDescriptor<ToolProject>())) ?? []
    let fitsNow = (try? ctx.fetch(FetchDescriptor<RepoFit>())) ?? []
    let model = FitsListModel(repo: sipple, fits: fitsNow, allProjects: all, search: "")
    check("list: in run order (best fit first), hidden out", model.projects.map(\.name) == ["uninstally", "Mole"])
    check("list: hidden counted in the footer", model.hiddenCount == 1 && model.footer.contains("1 hidden"))
    check("list: the footer has no count, the title row has it", !model.footer.contains("fits ·"))
    check("list: new since the run before marked", model.newIDs.count == 1
          && model.newIDs.contains(all.first { $0.name == "uninstally" }!.id))
    check("list: subtitle says how many and when", model.subtitle.hasPrefix("2 fits · last run"))
    let filtered = FitsListModel(repo: sipple, fits: fitsNow, allProjects: all, search: "",
                                 filters: FitFilters(hideStrongCopyleft: true))
    check("list: filters apply to the saved list, counted in the footer",
          filtered.projects.map(\.name) == ["uninstally"] && filtered.filteredCount == 1
          && filtered.footer.contains("1 left out by Fits filters"))
    check("sidebar count matches the list",
          FitsListModel.shown(fitsNow, byKey: FitsListModel.byKey(all), repo: sipple,
                              filters: FitFilters(hideStrongCopyleft: true), facts: [:]).count == 1)
    let bumpedFit = RepoFit(myRepoID: sipple.id, repoKey: "x/notes", rank: 9, why: "", isNew: false, isHidden: false,
                            score: 0.3, isBumped: true)
    let withBumped = FitsListModel(repo: sipple, fits: fitsNow.filter { $0.repoKey != "x/notes" } + [bumpedFit],
                                   allProjects: all, search: "")
    check("list: made-room fit shown under the list, not in it",
          withBumped.madeRoom.map(\.name) == ["notes"] && !withBumped.projects.map(\.name).contains("notes"))
    let capped = FitsListModel(repo: sipple, fits: fitsNow, allProjects: all, search: "", limit: 1)
    check("list: a lower limit shows at once", capped.projects.count == 1)
    let searched = FitsListModel(repo: sipple, fits: fitsNow, allProjects: all, search: "native")
    check("list: search narrows the fits", searched.projects.map(\.name) == ["uninstally"])
    check("90b8: a search counts matches of all fits", searched.subtitle.hasPrefix("1 of 2 fits match"))
    let noHits = FitsListModel(repo: sipple, fits: fitsNow, allProjects: all, search: "zzz-nothing")
    check("90b8: a search with no hits is a search, not 0 fits",
          noHits.projects.isEmpty && noHits.isSearching && noHits.fitCount == 2
          && noHits.subtitle.hasPrefix("0 of 2 fits match"))
    all.first { $0.name == "uninstally" }!.status = .topShelf
    let moved = FitsListModel(repo: sipple, fits: fitsNow, allProjects: all, search: "")
    check("list: a shelf move keeps the fit order", moved.projects.map(\.name) == ["uninstally", "Mole"])

    // 7b. My Repos folds after 5 rows, keeping the picked one in sight.
    let eight = Array(1...8)
    check("fold: first 5", SidebarFold.visible(eight, limit: 5, showAll: false) { _ in false } == [1, 2, 3, 4, 5])
    check("fold: picked row past the cut stays", SidebarFold.visible(eight, limit: 5, showAll: false) { $0 == 7 }
          == [1, 2, 3, 4, 5, 7])
    check("fold: Show more lists all", SidebarFold.visible(eight, limit: 5, showAll: true) { _ in false }.count == 8)
    check("fold: 5 or fewer, nothing folded", SidebarFold.visible([1, 2, 3], limit: 5, showAll: false) { _ in false }.count == 3)

    // 8. A clone's README on disk is read (README.md, any case).
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fits-readme-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try "hello from disk".write(to: dir.appendingPathComponent("Readme.md"), atomically: true, encoding: .utf8)
    check("clone README read from disk", ProjectFitsGitHub.readmeOnDisk(at: dir) == "hello from disk")
    try? FileManager.default.removeItem(at: dir)
    // Review C (M38): a fetched README is cut at 256 KB before cleanup; the
    // cleaned text a run keeps is the same, a small one is untouched, and
    // text that is not UTF-8 is still no README.
    let small = Data("# Tool\nCleans disks.".utf8)
    check("a small README is untouched", ProjectFitsGitHub.capped(small) == "# Tool\nCleans disks.")
    let huge = String(repeating: "Mac disk cleaner finds app leftovers. ", count: 40_000)   // about 1.5 MB
    let cut = ProjectFitsGitHub.capped(Data(huge.utf8)) ?? ""
    check("a huge README is cut", cut.utf8.count <= ProjectFitsGitHub.remoteReadmeLimit)
    check("its cleaned text is the same", FitScorer.cleanReadme(cut) == FitScorer.cleanReadme(huge))
    check("not UTF-8: no README", ProjectFitsGitHub.capped(Data([0xff, 0xfe, 0x00, 0xd8] + Array(repeating: 0x41, count: 300_000))) == nil)

}

let done = DispatchSemaphore(value: 0)
Task { @MainActor in
    do { try await run() } catch { check("setup: \(error)", false) }
    done.signal()
}
while done.wait(timeout: .now()) == .timedOut {
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
}
// Review 21 Dec: the GitHub facts are read once, and again only after the
// metadata store was written (a clone change no longer reloads them).
MainActor.assumeIsolated {
    var reads = 0
    ProjectFitsRunner.factsSource = { reads += 1; return [:] }
    _ = ProjectFitsRunner.facts(reload: true)
    let first = reads
    _ = ProjectFitsRunner.facts(); _ = ProjectFitsRunner.facts()
    check("facts are not read again on every ask", reads == first)
    ProjectFitsRunner.metadataChanged()
    _ = ProjectFitsRunner.facts()
    check("a write to the GitHub info store reads them again once", reads == first + 1)
    _ = ProjectFitsRunner.facts()
    check("and only once", reads == first + 1)
}
// Review C (M37): the repo list says when the page limit stopped it.
check("five full pages: stopped at the limit", ProjectFitsGitHub.stoppedAtLimit(pagesRead: 5, lastPageCount: 100))
check("a short last page: the whole list", !ProjectFitsGitHub.stoppedAtLimit(pagesRead: 5, lastPageCount: 40))
check("fewer pages: the whole list", !ProjectFitsGitHub.stoppedAtLimit(pagesRead: 2, lastPageCount: 100))
try? FileManager.default.removeItem(at: backups)
exit(failures == 0 ? 0 : 1)
