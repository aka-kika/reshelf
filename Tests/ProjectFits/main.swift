import Foundation
import SwiftData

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

func candidate(_ name: String, top: Bool, _ text: String) -> FitScorer.Candidate {
    FitScorer.Candidate(key: "test/\(name)", name: name, isTopShelf: top, text: text)
}

@MainActor
func run() throws {
    // 1. README cleaning drops code, badges and link targets, keeps labels.
    let readme = """
    # Sipple ![badge](https://img.shields.io/x.svg)
    Scores Mac apps. See [the docs](https://example.com/docs).
    ```swift
    let secret = codeThatShouldNotCount()
    ```
    <img src="x.png"> Uninstall with care.
    """
    let clean = FitScorer.cleanReadme(readme)
    check("cleaning keeps prose", clean.contains("Scores Mac apps") && clean.contains("the docs")
          && clean.contains("Uninstall with care"))
    check("cleaning drops code, badges, links and html",
          !clean.contains("codeThatShouldNotCount") && !clean.contains("shields") && !clean.contains("example.com")
          && !clean.contains("img"))

    // 2. Tokens: stop words out, plurals trimmed, hyphen words both ways.
    let toks = FitScorer.tokens("The menu-bar agents and Agent tools")
    check("hyphen word kept whole and split", toks.contains("menubar") && toks.contains("menu") && toks.contains("bar"))
    check("plural meets singular", toks.filter { $0 == "agent" }.count == 2)
    check("stop words out", !toks.contains("the") && !toks.contains("and") && !toks.contains("tool"))

    // 3. Ranking: the repo sharing the project's rare words wins; a repo with
    // one coincidental word does not fit at all.
    let project = "uninstaller that finds leftover preference files caches and launch agents after removing an application bundle"
    let cands = [
        candidate("cleaner", top: false, "uninstaller removes application bundle leftover caches preference files launch agents"),
        candidate("notes", top: true, "markdown notes editor with folders and sync"),
        candidate("weather", top: false, "weather forecast widget"),
        candidate("bundler", top: true, "application bundle tool, finds leftover caches"),
        candidate("oneword", top: false, "a game about caches"),
    ]
    let ordered = FitScorer.ordered(FitScorer.score(project: project, candidates: cands))
    check("best match first", ordered.first?.candidate.name == "cleaner")
    let picked = FitScorer.pick(ordered, hidden: [])
    let names = picked.map(\.candidate.name)
    check("unrelated repos left out", !names.contains("notes") && !names.contains("weather"))
    check("one shared word is not a fit", !names.contains("oneword"))
    check("best fit first, whichever shelf (round 2)", names == ["cleaner", "bundler"])
    check("hidden repos never come back in a pick",
          !FitScorer.pick(ordered, hidden: ["test/cleaner"]).map(\.candidate.name).contains("cleaner"))
    check("nothing fits gives an empty list",
          FitScorer.pick(FitScorer.ordered(FitScorer.score(project: "quantum chemistry lattice",
                                                           candidates: cands)), hidden: []).isEmpty)
    check("fallback why names the shared words", FitScorer.fallbackWhy(ordered[0]).hasPrefix("Shares: "))
    // 31 Dec: a reason that names her own feature as the shelf repo's.
    let hers = "Right click a repo. The inspector shows **up to date** or **updates available**, with a one-click **Pull**. Saves links, posts, videos and repos from the share sheet or paste on the Mac."
    let notes = "Tack: pin a thought from the menu bar. Checklists, reminders, tags and Markdown."
    check("a why line with her own feature first is caught",
          FitScorer.whyNamesHerOwn("The inspector shows up to date or updates available, with a one click Pull: her project could use it.",
                                   project: hers, shelf: notes))
    check("the same words are fine when the shelf repo says them too",
          !FitScorer.whyNamesHerOwn("The inspector shows up to date or updates available, with a one click Pull.",
                                    project: hers, shelf: notes + " The inspector shows up to date or updates available with a one-click pull."))
    check("her words later in the line are fine",
          !FitScorer.whyNamesHerOwn("Capture a display, window, or selected area as a screenshot or recording. It would capture links, posts, videos and repos from the share sheet or paste on the Mac.",
                                    project: hers, shelf: "Capture a display, window, or selected area as a screenshot or recording."))
    check("a short or empty why line is never caught",
          !FitScorer.whyNamesHerOwn("", project: hers, shelf: notes) && !FitScorer.whyNamesHerOwn("Shares: repo, inspector", project: hers, shelf: notes))

    // 4. Round 2: no fixed slots. At most the limit; an equal fit goes to
    //    Top Shelf; a better Collector fit beats a weaker Top Shelf one.
    let many = (0..<20).map { candidate("t\($0)", top: true, "uninstaller leftover caches bundle \($0)") }
        + (0..<20).map { candidate("c\($0)", top: false, "uninstaller leftover caches bundle \($0)") }
    let scoredMany = FitScorer.score(project: project, candidates: many)
    check("default limit is 15", FitScorer.pick(scoredMany, hidden: []).count == 15)
    check("limit 25 keeps 25", FitScorer.pick(scoredMany, hidden: [], limit: 25).count == 25)
    check("equal fits: Top Shelf first",
          FitScorer.pick(scoredMany, hidden: [], limit: 20).allSatisfy(\.candidate.isTopShelf))
    let weakTop = [candidate("weak-top", top: true, "uninstaller caches and a lot of unrelated words about weather maps music"),
                   candidate("strong-collector", top: false, "uninstaller leftover caches preference files launch agents bundle")]
    check("a better Collector fit beats a weaker Top Shelf one",
          FitScorer.pick(FitScorer.score(project: project, candidates: weakTop + cands), hidden: [])
            .first?.candidate.name == "strong-collector")
    check("shortlist follows the limit", FitScorer.shortlistCount(for: 10) == 20
          && FitScorer.shortlistCount(for: 25) == 35)

    // 4b. A shelf repo that fits many of her repos is pushed down, so the
    //     one specific to this project wins (round 2: imark, cortex in 5 of 11).
    let pushProject = "markdown image library tags folders alt text photos"
    let others = ["markdown editor with folders", "markdown editor for agents", "markdown library browser", "wiki"]
    let push = [candidate("generic-md", top: false, "markdown notes editor library tags folders"),
                candidate("photos", top: false, "image library photos tags alt text")]
    let without = FitScorer.ordered(FitScorer.score(project: pushProject, candidates: push + cands))
    let with = FitScorer.ordered(FitScorer.score(project: pushProject, others: others, candidates: push + cands))
    let generic = with.first { $0.candidate.name == "generic-md" }
    check("generic repo counts how many of her repos it fits", (generic?.breadth ?? 0) >= 2)
    check("generic repo scores lower with her other repos known",
          (generic?.score ?? 1) < (without.first { $0.candidate.name == "generic-md" }?.score ?? 0))
    check("the specific repo comes first", with.first?.candidate.name == "photos")

    // 4c. Round 3: a GPL repo is pushed below an equal non-GPL one, and
    //     older why lines are written again after a scoring version bump.
    var gpl = candidate("gpl-twin", top: false, "uninstaller leftover caches preference files launch agents bundle")
    gpl.isStrongCopyleft = true
    let mit = candidate("mit-twin", top: false, "uninstaller leftover caches preference files launch agents bundle")
    // Review C (M34): a tie on score, shelf and name is settled by the key,
    // whatever order the repos came in.
    let sameA = FitScorer.Scored(candidate: .init(key: "b/twin", name: "twin", isTopShelf: false, text: ""), score: 1, sharedTerms: [])
    let sameB = FitScorer.Scored(candidate: .init(key: "a/twin", name: "twin", isTopShelf: false, text: ""), score: 1, sharedTerms: [])
    check("a full tie is ordered by key, either way in",
          FitScorer.ordered([sameA, sameB]).map(\.candidate.key) == ["a/twin", "b/twin"]
          && FitScorer.ordered([sameB, sameA]).map(\.candidate.key) == ["a/twin", "b/twin"])
    let twins = FitScorer.ordered(FitScorer.score(project: project, candidates: [gpl, mit] + cands))
    let gplAt = twins.firstIndex { $0.candidate.name == "gpl-twin" } ?? -1
    let mitAt = twins.firstIndex { $0.candidate.name == "mit-twin" } ?? -1
    check("GPL ranks below an equal non-GPL fit", mitAt >= 0 && gplAt > mitAt
          && twins[gplAt].score < twins[mitAt].score * 0.75)
    check("GPL fit is still a fit (lowered, not removed)",
          FitScorer.pick(twins, hidden: []).contains { $0.candidate.name == "gpl-twin" })
    check("GPL and AGPL count, LGPL does not", FitFilters.isStrongCopyleft("GPL-3.0")
          && FitFilters.isStrongCopyleft("AGPL-3.0") && !FitFilters.isStrongCopyleft("LGPL-2.1"))
    check("why lines from an older version are written again",
          !FitScorer.whyIsCurrent(runSignature: "v2 limit 15")
            && FitScorer.whyIsCurrent(runSignature: FitScorer.runSignature(limit: 15))
            && FitScorer.whyIsCurrent(runSignature: ""))

    let olderList = FitScorer.reorderedForCopyleft([("gpl", 0, 0.14, "GPL-3.0"), ("mit", 1, 0.13, "MIT"),
                                              ("mit2", 2, 0.09, "MIT")]).map(\.0)
    check("a list saved before v3 shows GPL lower at once", olderList == ["mit", "gpl", "mit2"])
    check("unscored saved lists keep their order",
          FitScorer.reorderedForCopyleft([("gpl", 0, 0.0, "GPL-3.0"), ("mit", 1, 0.0, "MIT")]).map(\.0) == ["gpl", "mit"])

    // 5. Merge: hidden stay hidden, new gets the dot, gone ones drop, first run marks nothing.
    let prev = [FitMerge.Row(key: "a", rank: 0, why: "", isNew: false, isHidden: false),
                FitMerge.Row(key: "h", rank: 1, why: "", isNew: false, isHidden: true),
                FitMerge.Row(key: "gone", rank: 2, why: "", isNew: false, isHidden: false)]
    let merged = FitMerge.merge(previous: prev, found: [("h", "x"), ("b", "new one"), ("a", "again")], isFirstRun: false)
    check("hidden repo stays hidden, once", merged.filter { $0.key == "h" }.count == 1
          && merged.first { $0.key == "h" }?.isHidden == true)
    check("new repo marked new", merged.first { $0.key == "b" }?.isNew == true)
    check("known repo not new", merged.first { $0.key == "a" }?.isNew == false)
    check("repo not found again is dropped", !merged.contains { $0.key == "gone" })
    check("first run marks nothing new",
          FitMerge.merge(previous: [], found: [("a", ""), ("b", "")], isFirstRun: true).allSatisfy { !$0.isNew })

    // 5b. New Fits: only repos added or changed since the last run,
    //     merged into the saved list by score.
    let lastRun = Date(timeIntervalSince1970: 1_000_000)
    let changed = FitIncremental.changed([
        ("old", lastRun.addingTimeInterval(-100), nil),
        ("added", lastRun.addingTimeInterval(100), nil),
        ("pushed", lastRun.addingTimeInterval(-100), lastRun.addingTimeInterval(50)),
        ("stale", lastRun.addingTimeInterval(-100), lastRun.addingTimeInterval(-10)),
    ], since: lastRun)
    check("new and changed repos found, the rest left alone", changed == ["added", "pushed"])
    let savedList = [FitIncremental.Saved(key: "a", why: "a why", score: 0.20, isTopShelf: false),
                     FitIncremental.Saved(key: "pushed", why: "old why", score: 0.30, isTopShelf: false),
                     FitIncremental.Saved(key: "gone", why: "", score: 0.25, isTopShelf: true),
                     FitIncremental.Saved(key: "c", why: "c why", score: 0.10, isTopShelf: false)]
    let newList = [FitIncremental.Saved(key: "added", why: "", score: 0.15, isTopShelf: true),
                   FitIncremental.Saved(key: "tie", why: "", score: 0.10, isTopShelf: true)]
    let mergedRun = FitIncremental.merge(saved: savedList, new: newList, changed: ["added", "pushed", "tie"],
                                         onShelf: ["a", "pushed", "c", "added", "tie"], limit: 3)
    check("new fits slot in by score; changed and gone ones re-checked or dropped; limit kept",
          mergedRun.map(\.key) == ["a", "added", "tie"])
    check("tie goes to Top Shelf", FitIncremental.merge(saved: savedList, new: newList, changed: [],
                                                       onShelf: ["c"], limit: 5).map(\.key) == ["added", "tie", "c"])
    // 5b2. The limit: kept (pinned) fits keep their place; saved fits that
    //      lose theirs "made room" (only ones that were on the list before).
    let s = { (k: String, sc: Double, pin: Bool) in FitIncremental.Saved(key: k, why: "", score: sc, isTopShelf: false, isPinned: pin) }
    let lim = FitIncremental.applyLimit([s("a", 0.9, false), s("b", 0.8, false), s("weak", 0.1, true), s("new", 0.85, false)],
                                        pinned: ["weak"], previous: ["a", "b", "weak"], limit: 3)
    check("kept fit stays though weakest", lim.list.map(\.key) == ["a", "new", "weak"])
    check("saved fit pushed off made room", lim.madeRoom.map(\.key) == ["b"])
    let lim2 = FitIncremental.applyLimit([s("x", 0.5, false), s("y", 0.4, false)], pinned: [], previous: [], limit: 1)
    check("a fit never listed before does not count as made room", lim2.madeRoom.isEmpty)
    let pinnedChanged = FitIncremental.mergeLimited(saved: [s("p", 0.2, true), s("q", 0.5, false)], new: [],
                                                    changed: ["p", "q"], onShelf: ["p", "q"], limit: 5)
    check("a kept fit stays through New Fits even when it changed", pinnedChanged.list.map(\.key) == ["p"])
    // 86ba: a changed saved fit outside the shortlist was not scored again,
    // so it keeps its place; one scored again and not picked goes.
    let outside = FitIncremental.mergeLimited(saved: [s("far", 0.3, false), s("near", 0.4, false)], new: [],
                                              changed: ["far", "near"], onShelf: ["far", "near"], limit: 5,
                                              rescored: ["near"])
    check("86ba: a changed fit New Fits did not look at again stays", outside.list.map(\.key) == ["far"])

    check("run signature names version and limit",
          FitScorer.runSignature(limit: 15) != FitScorer.runSignature(limit: 20))

    // 5c. Settings > Fits filters.
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let monthsAgo = { (m: Int) in Calendar(identifier: .gregorian).date(byAdding: .month, value: -m, to: now)! }
    var f = FitFilters()
    check("no filter lets everything through",
          f.allows(projectLanguage: "Swift", language: "", isArchived: true, license: "AGPL-3.0", updated: nil, now: now)
          && !f.isActive && f.signature.isEmpty)
    f.sameLanguage = true
    check("same language: match passes, ignoring case",
          f.allows(projectLanguage: "Swift", language: "swift", isArchived: false, license: "MIT", updated: nil, now: now))
    check("same language: other or unknown language left out",
          !f.allows(projectLanguage: "Swift", language: "Rust", isArchived: false, license: "MIT", updated: nil, now: now)
          && !f.allows(projectLanguage: "Swift", language: "", isArchived: false, license: "MIT", updated: nil, now: now))
    check("same language: her repo has none, nothing to compare",
          f.allows(projectLanguage: "", language: "Rust", isArchived: false, license: "MIT", updated: nil, now: now))
    f = FitFilters(hideStrongCopyleft: true)
    check("GPL and AGPL hidden, LGPL and MIT kept",
          !f.allows(projectLanguage: "", language: "", isArchived: false, license: "GPL-3.0", updated: nil, now: now)
          && !f.allows(projectLanguage: "", language: "", isArchived: false, license: "AGPL-3.0", updated: nil, now: now)
          && f.allows(projectLanguage: "", language: "", isArchived: false, license: "LGPL-3.0", updated: nil, now: now)
          && f.allows(projectLanguage: "", language: "", isArchived: false, license: "MIT", updated: nil, now: now))
    f = FitFilters()
    check("no clear license is never a fit, with no filter on (Kika, 29 Nov)",
          ["", "none", "NOASSERTION", "other", " Other "].allSatisfy {
              !f.allows(projectLanguage: "", language: "", isArchived: false, license: $0, updated: nil, now: now)
          }
          && f.allows(projectLanguage: "", language: "", isArchived: false, license: "Apache-2.0", updated: nil, now: now)
          && f.allows(projectLanguage: "", language: "", isArchived: false, license: "GPL-3.0", updated: nil, now: now))
    check("one test for no clear license (the row mark calls it too)",
          FitFilters.hasNoClearLicense("") && FitFilters.hasNoClearLicense("NOASSERTION")
          && !FitFilters.hasNoClearLicense("MIT") && !FitFilters.hasNoClearLicense("GPL-3.0"))
    f = FitFilters(hideArchived: true)
    check("archived hidden", !f.allows(projectLanguage: "", language: "", isArchived: true, license: "MIT", updated: nil, now: now))
    f = FitFilters(updated: .sixMonths)
    check("updated in the last 6 months: 5 months ago passes, 7 and unknown do not",
          f.allows(projectLanguage: "", language: "", isArchived: false, license: "MIT", updated: monthsAgo(5), now: now)
          && !f.allows(projectLanguage: "", language: "", isArchived: false, license: "MIT", updated: monthsAgo(7), now: now)
          && !f.allows(projectLanguage: "", language: "", isArchived: false, license: "MIT", updated: nil, now: now))
    check("stored facts fill in: licence and push date",
          !FitFilters(updated: .threeMonths).allows(projectLanguage: "", facts: RepoFacts(pushedAt: monthsAgo(4)),
                                                    license: "", lastUpdated: nil, now: now)
          && !FitFilters(hideStrongCopyleft: true).allows(projectLanguage: "", facts: RepoFacts(license: "GPL-2.0"),
                                                          license: "", lastUpdated: nil, now: now))
    check("a filter changes the run signature",
          FitScorer.runSignature(limit: 15, filters: FitFilters(hideArchived: true).signature)
          != FitScorer.runSignature(limit: 15))
    let suite = UserDefaults(suiteName: "reshelf-fits-test-\(UUID().uuidString)")!
    suite.set(true, forKey: FitFilters.sameLanguageKey)
    suite.set("lastYear", forKey: FitFilters.updatedKey)
    check("filters read from settings", FitFilters.current(suite) == FitFilters(sameLanguage: true, updated: .lastYear))

    // 5d. A repo's own filter (right-click > Filter): JSON round trip,
    //     missing or odd values read safely, summary in plain words.
    let own = FitSettings(filters: FitFilters(sameLanguage: true, hideStrongCopyleft: true), limit: 10)
    check("own filter round trip", FitSettings.decode(own.json) == own)
    check("empty means the main filter", FitSettings.decode("") == nil
          && FitSettings.resolved(ownJSON: "", main: FitSettings(limit: 20)).limit == 20)
    check("own filter wins over the main one", FitSettings.resolved(ownJSON: own.json, main: FitSettings()) == own)
    check("odd limit and missing keys read as defaults",
          FitSettings.decode(#"{"limit": 7, "filters": {"hideArchived": true}}"#)
            == FitSettings(filters: FitFilters(hideArchived: true), limit: FitScorer.defaultLimit))
    check("summary in plain words", own.summary == "same language only, no GPL or AGPL, at most 10"
          && FitSettings().summary == "no filters, at most 15")
    let mainSuite = UserDefaults(suiteName: "reshelf-fits-main-\(UUID().uuidString)")!
    mainSuite.set(20, forKey: FitScorer.limitKey)
    mainSuite.set(true, forKey: FitFilters.hideArchivedKey)
    check("main filter read from settings",
          FitSettings.main(mainSuite) == FitSettings(filters: FitFilters(hideArchived: true), limit: 20))

    // 6. Saved fits in the store.
    let ctx = try makeContext()
    let shelfRow = ToolProject(name: "Cleaner", githubURL: "https://github.com/Test/Cleaner", status: .topShelf, license: "MIT")
    ctx.insert(shelfRow)
    try ctx.save()
    let added = ProjectFitsService.add([("kika/Sipple", "https://github.com/kika/Sipple", "Scores apps")], in: ctx)
    check("repo added to the sidebar", added.count == 1 && added[0].displayName == "Sipple")
    check("adding it again does nothing",
          ProjectFitsService.add([("KIKA/sipple", "https://github.com/kika/Sipple", "")], in: ctx).isEmpty)
    let sipple = added[0]
    ProjectFitsService.applyRun(repoID: sipple.id, found: [("test/cleaner", "Finds leftovers")],
                                scores: ["test/cleaner": 0.12], matchText: "sipple text",
                                signature: FitScorer.runSignature(limit: 15), note: "", in: ctx)
    check("run saved with its time", sipple.lastRunAt != nil && sipple.previousRunAt == nil)
    check("score, match text and signature saved", ProjectFitsService.fits(for: sipple.id, in: ctx).first?.score == 0.12
          && sipple.matchText == "sipple text" && sipple.runSignature == FitScorer.runSignature(limit: 15))
    check("fit saved", ProjectFitsService.fits(for: sipple.id, in: ctx).map(\.repoKey) == ["test/cleaner"])
    ProjectFitsService.setHidden(true, repoKey: "test/cleaner", repoID: sipple.id, in: ctx)
    ProjectFitsService.applyRun(repoID: sipple.id, found: [("test/cleaner", "again"), ("test/other", "new")],
                                note: "", in: ctx)
    let after = ProjectFitsService.fits(for: sipple.id, in: ctx)
    check("hidden fit survives the next run hidden", after.first { $0.repoKey == "test/cleaner" }?.isHidden == true)
    check("second run remembers the first", sipple.previousRunAt != nil)
    check("new fit after a re-run has the dot", after.first { $0.repoKey == "test/other" }?.isNew == true)

    ProjectFitsService.setOwnSettings(own, for: sipple.id, in: ctx)
    check("own filter saved on the repo", sipple.hasOwnFitSettings && FitSettings.decode(sipple.fitSettingsJSON) == own)

    // 6b. Made room and Keep in the store.
    ProjectFitsService.applyRun(repoID: sipple.id, found: [("test/a", "a"), ("test/b", "b")],
                                scores: ["test/a": 0.3, "test/b": 0.2],
                                madeRoom: [FitIncremental.Saved(key: "test/old", why: "old why", score: 0.25, isTopShelf: false)],
                                note: "", in: ctx)
    var nowFits = ProjectFitsService.fits(for: sipple.id, in: ctx)
    check("made-room fit saved as pushed off", nowFits.first { $0.repoKey == "test/old" }?.isBumped == true
          && nowFits.first { $0.repoKey == "test/old" }?.why == "old why")
    ProjectFitsService.keep("test/old", repoID: sipple.id, limit: 2, in: ctx)
    nowFits = ProjectFitsService.fits(for: sipple.id, in: ctx)
    let oldFit = nowFits.first { $0.repoKey == "test/old" }
    check("Keep puts it back, pinned", oldFit?.isPinned == true && oldFit?.isBumped == false)
    check("the weakest other fit made room instead", nowFits.first { $0.repoKey == "test/b" }?.isBumped == true
          && nowFits.first { $0.repoKey == "test/a" }?.isBumped == false)
    ProjectFitsService.setPinned(false, repoKey: "test/old", repoID: sipple.id, in: ctx)
    check("Unpin: still listed, no longer kept", ProjectFitsService.fits(for: sipple.id, in: ctx)
          .first { $0.repoKey == "test/old" }.map { !$0.isPinned && !$0.isBumped } == true)
    ProjectFitsService.setPinned(true, repoKey: "test/old", repoID: sipple.id, in: ctx)
    check("ranks follow the score", nowFits.filter { !$0.isBumped && !$0.isHidden }.sorted { $0.rank < $1.rank }
          .map(\.repoKey) == ["test/a", "test/old"])

    // 7. Backups carry My Repos; an old file without them still reads.
    CatalogBackupService.myReposSource = { context, _ in
        if let context { ProjectFitsService.refreshSnapshot(in: context) }
        return ProjectFitsService.latestSnapshot
    }
    let projects = (try? ctx.fetch(FetchDescriptor<ToolProject>())) ?? []
    check("backup written", CatalogBackupService.writeSnapshot(projects, reason: "Before a test"))
    guard let file = CatalogBackupService.snapshotURLs().first,
          let data = try? Data(contentsOf: file) else { check("backup file", false); return }
    let rows = (try? CatalogExportService.decodeMyRepos(data)) ?? []
    check("backup has the repo and its fits (hidden, listed, kept, made room)", rows.count == 1 && rows[0].fits.count == 4)
    check("backup carries kept and made-room fits", rows[0].fits.first { $0.repo == "test/old" }?.isPinned == true
          && rows[0].fits.first { $0.repo == "test/b" }?.isBumped == true)
    check("backup carries the own filter", rows[0].fitSettings.flatMap(FitSettings.decode) == own)
    check("fit row names the shelf repo", rows[0].fits.first { $0.repo == "test/cleaner" }?.name == "Cleaner"
          && rows[0].fits.first { $0.repo == "test/cleaner" }?.shelf == "topShelf")
    let old = Data(#"{"exportedAt":"2026-01-01T00:00:00Z","app":"reshelf","version":1,"projectCount":0,"projects":[]}"#.utf8)
    check("file from before Project fits reads", ((try? CatalogExportService.decodeMyRepos(old)) ?? [MyRepoDTO(
        fullName: "x", githubURL: "", summary: "", addedAt: Date(), sortIndex: 0, lastRunNote: "", fits: [])]).isEmpty)

    // 7b. Sidebar layout (Settings > General > Sidebar): order, hidden,
    //     Library always shown, Reset removes it, files carry it.
    let side = UserDefaults(suiteName: "reshelf-sidebar-\(UUID().uuidString)")!
    check("sidebar: default when nothing saved", SidebarLayout.current(side) == SidebarLayout()
          && SidebarLayout.current(side).visibleOrder == SidebarLayout.sections)
    var layout = SidebarLayout(order: ["Tags", "Library", "Bogus"], hidden: ["Folders", "Library"])
    layout.save(side)
    let back = SidebarLayout.current(side)
    check("sidebar: order kept, unknown dropped, missing appended",
          back.order == ["Tags", "Library", "My Repos", "Folders", "Categories"])
    check("sidebar: hidden kept, Library can't hide", back.hidden == ["Folders"]
          && back.visibleOrder == ["Tags", "Library", "My Repos", "Categories"])
    SidebarLayout().save(side)
    check("sidebar: Reset removes the setting", side.string(forKey: SidebarLayout.storageKey) == nil)
    layout = SidebarLayout(order: ["Categories", "Library", "My Repos", "Folders", "Tags"], hidden: ["Tags"])
    let snap = CatalogSnapshotDTO(exportedAt: Date(), app: "reshelf", version: 1, projectCount: 0, projects: [],
                                  folders: [], reason: nil, sidebarLayout: layout)
    let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
    let snapData = try encoder.encode(snap)
    SidebarLayout.applyIfPresent(snapData, to: side)
    check("sidebar: a backup carries it and Restore puts it back", SidebarLayout.current(side) == layout)
    let plain = try encoder.encode(CatalogSnapshotDTO(exportedAt: Date(), app: "reshelf", version: 1, projectCount: 0,
                                                      projects: [], folders: [], reason: nil, sidebarLayout: nil))
    SidebarLayout.applyIfPresent(plain, to: side)
    check("sidebar: a file without one leaves hers alone", SidebarLayout.current(side) == layout)

    // 8. Restore into another store adds the repo with its fits; an existing repo keeps its own list.
    let ctx2 = try makeContext()
    check("merge adds the missing repo", ProjectFitsService.merge(rows, in: ctx2) == 1)
    let restored = ProjectFitsService.repos(in: ctx2)
    check("restored repo has its fits, kept and made-room ones",
          restored.count == 1 && ProjectFitsService.fits(for: restored[0].id, in: ctx2).contains { $0.isPinned }
          && ProjectFitsService.fits(for: restored[0].id, in: ctx2).contains { $0.isBumped })
    check("restored repo keeps its own filter", FitSettings.decode(restored[0].fitSettingsJSON) == own)
    ProjectFitsService.setOwnSettings(nil, for: sipple.id, in: ctx)
    check("Use Main Filter clears it", !sipple.hasOwnFitSettings)
    check("merge again adds nothing", ProjectFitsService.merge(rows, in: ctx2) == 0)

    // Second look 2: on an empty shelf, Remove from Sidebar's labelled backup
    // holds only My Repos; restoring it puts the repo and its fits back and
    // says so (it said "Nothing to restore").
    do {
        let lone = try makeContext()
        let mine = MyRepo(fullName: "kika/lonely", githubURL: "https://github.com/kika/lonely", sortIndex: 0)
        lone.insert(mine)
        for (i, key) in ["a/one", "b/two"].enumerated() {
            lone.insert(RepoFit(myRepoID: mine.id, repoKey: key, rank: i, why: "", isNew: false, isHidden: false))
        }
        try lone.save()
        ProjectFitsService.refreshSnapshot(in: lone)   // as every service save does
        let loneDir = backups.appendingPathComponent("lonely")
        CatalogBackupService.backupsDirectoryOverride = loneDir
        CatalogBackupService.myReposRestorer = { rows, context in ProjectFitsService.mergeCounting(rows, in: context) }
        check("remove on an empty shelf writes its backup", ProjectFitsService.removeWithBackup(mine, in: lone))
        check("the repo is gone", ProjectFitsService.repos(in: lone).isEmpty)
        if let file = CatalogBackupService.snapshotURLs().first {
            let result = CatalogBackupService.restore(from: file, puttingBackChanges: false, into: lone, snapshotDate: "now")
            let back = ProjectFitsService.repos(in: lone)
            check("restore puts the repo and its fits back", back.map(\.fullName) == ["kika/lonely"]
                  && ProjectFitsService.fits(for: back[0].id, in: lone).count == 2)
            check("the result counts them", result.myRepos == 1 && result.myRepoFits == 2)
            let said = CatalogBackupService.restoreMessage(result)
            check("Restore says what it did", !said.hasPrefix("Nothing") && said.contains("1 of your repos under My Repos with 2 fits"))
        } else { check("labelled backup on disk", false) }
        check("the preview names them", CatalogBackupService.restorePreview(missing: 0, changed: 0, myRepos: 1, myRepoFits: 2,
              puttingBackChanges: false).hasPrefix("No shelf repo is missing; puts back 1 of your repos under My Repos with 2 fits."))
        CatalogBackupService.backupsDirectoryOverride = backups
    }

    // 9. Remove from Sidebar removes the fits, never the shelf repo.
    // Review C (M6): the word-count cache gives the same scores, also when
    // some texts changed between the passes (as the shortlist's READMEs do).
    do {
        var cands = (0..<60).map { i in
            FitScorer.Candidate(key: "o/r\(i)", name: "r\(i)", isTopShelf: i % 9 == 0,
                                text: "tool \(i % 7) cleaner leftovers swift app number\(i % 13) mac disk",
                                isStrongCopyleft: i % 11 == 0)
        }
        let project = "Mac disk cleaner that finds app leftovers, written in Swift"
        let others = ["Image library with tags", "notes app"]
        let cache = FitScorer.TermCountCache()
        func same(_ a: [FitScorer.Scored], _ b: [FitScorer.Scored]) -> Bool {
            // Within rounding: sums over a dictionary run in a per-process
            // order, so the last bit can differ (it did before the cache too).
            a.count == b.count && zip(a, b).allSatisfy { $0.candidate.key == $1.candidate.key
                && abs($0.score - $1.score) < 1e-12 && Set($0.sharedTerms) == Set($1.sharedTerms)
                && $0.breadth == $1.breadth }
        }
        let firstOK = same(FitScorer.score(project: project, others: others, candidates: cands, cache: cache),
                           FitScorer.score(project: project, others: others, candidates: cands))
        cands[3].text += " uninstaller readme text"
        cands[40].text = "something else entirely"
        let secondOK = same(FitScorer.score(project: project, others: others, candidates: cands, cache: cache),
                            FitScorer.score(project: project, others: others, candidates: cands))
        check("cached word counts give the same scores, both passes", firstOK && secondOK)
    }
    // Review C (F9): the name table gives what first(where:) gave, row by row.
    let named = [ToolProject(name: "First", githubURL: "https://github.com/Dup/Repo"),
                 ToolProject(name: "Second", githubURL: "https://github.com/dup/repo.git"),
                 ToolProject(name: "Other", githubURL: "https://github.com/x/y")]
    let table = FitNames.byKey(named)
    let keys = ["dup/repo", "x/y", "not/here"]
    check("one name table equals the row-by-row lookup", keys.allSatisfy { key in
        (table[key] ?? key) == (named.first { GitHubRepositoryURL.dedupKey(for: $0.githubURL) == key }?.name ?? key)
    })
    ProjectFitsService.remove(sipple, in: ctx)
    check("repo and fits gone", ProjectFitsService.repos(in: ctx).isEmpty
          && ((try? ctx.fetch(FetchDescriptor<RepoFit>())) ?? []).isEmpty)
    check("shelf repo untouched", ((try? ctx.fetch(FetchDescriptor<ToolProject>())) ?? []).count == 1)

    // Review 21 Dec: the language goes in with the repo, and a failed save
    // adds or removes nothing.
    let ctxL = try makeContext()
    let lango = ProjectFitsService.add([("kika/Lango", "https://github.com/kika/Lango", "")],
                                       languages: ["kika/lango": "Swift"], in: ctxL)
    check("her repo's language is set before the save", lango.first?.language == "Swift")
    CatalogSave.failureForTesting = NSError(domain: "test", code: 1)
    check("a failed save adds no repo",
          ProjectFitsService.add([("kika/Gone", "https://github.com/kika/Gone", "")], in: ctxL).isEmpty
          && !ProjectFitsService.repos(in: ctxL).contains { $0.fullName == "kika/Gone" })
    check("a failed save keeps a removed repo",
          !ProjectFitsService.remove(lango[0], in: ctxL)
          && ProjectFitsService.repos(in: ctxL).contains { $0.fullName == "kika/Lango" })
    CatalogSave.failureForTesting = nil
    // Light review, 21 Dec: a My Repos restore that cannot be saved counts nothing.
    let savedRepos = ProjectFitsService.snapshot(in: ctxL)
    let ctxR = try makeContext()
    CatalogSave.failureForTesting = NSError(domain: "test", code: 1)
    let failedBack = ProjectFitsService.mergeCounting(savedRepos, in: ctxR)
    CatalogSave.failureForTesting = nil
    check("a failed My Repos restore says nothing was put back",
          failedBack.repos == 0 && failedBack.fits == 0 && ProjectFitsService.repos(in: ctxR).isEmpty)
    check("it puts them back once the disk has room",
          ProjectFitsService.mergeCounting(savedRepos, in: ctxR).repos == savedRepos.count && !savedRepos.isEmpty)
}

MainActor.assumeIsolated {
    do { try run() } catch { check("setup: \(error)", false) }
}
try? FileManager.default.removeItem(at: backups)
exit(failures == 0 ? 0 : 1)
