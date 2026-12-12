import Foundation
import SwiftData

var failures = 0
func check(_ name: String, _ ok: Bool) {
    print((ok ? "PASS: " : "FAIL: ") + name)
    if !ok { failures += 1 }
}

let work = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try? FileManager.default.removeItem(at: work)
try! FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
let backups = work.appendingPathComponent("backups")
CatalogBackupService.backupsDirectoryOverride = backups
FitsInbox.fileOverride = work.appendingPathComponent("fits-inbox.jsonl")

@MainActor
func makeContext() throws -> ModelContext {
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = try ModelContainer(for: ToolProject.self, CatalogFolder.self, MyRepo.self, RepoFit.self,
                                       configurations: config)
    return ModelContext(container)
}

func write(_ lines: [String]) {
    try! (lines.joined(separator: "\n") + "\n").write(to: FitsInbox.fileURL, atomically: true, encoding: .utf8)
}

func labelledBackups() -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: backups.path)) ?? []).filter { $0.hasSuffix("-before.json") }
}

@MainActor
func run() throws {
    let ctx = try makeContext()
    ctx.insert(ToolProject(name: "Mantis", githubURL: "https://github.com/guoyingtao/Mantis"))
    let karvel = MyRepo(fullName: "kika/Karvel", githubURL: "https://github.com/kika/Karvel")
    let mcpock = MyRepo(fullName: "kika/mcpock", githubURL: "https://github.com/kika/mcpock", sortIndex: 1)
    ctx.insert(karvel)
    ctx.insert(mcpock)
    let mantis = RepoFit(myRepoID: karvel.id, repoKey: "guoyingtao/mantis", rank: 0, why: "", isNew: true, isHidden: false)
    let shelf = RepoFit(myRepoID: karvel.id, repoKey: "ssamsenpai/shelf", rank: 1, why: "", isNew: false, isHidden: false)
    let also = RepoFit(myRepoID: karvel.id, repoKey: "x/also", rank: 2, why: "", isNew: false, isHidden: false)
    let mcpMantis = RepoFit(myRepoID: mcpock.id, repoKey: "guoyingtao/mantis", rank: 0, why: "", isNew: false, isHidden: false)
    let switchA = RepoFit(myRepoID: mcpock.id, repoKey: "a/claude-mcp-switch", rank: 1, why: "", isNew: false, isHidden: false)
    for fit in [mantis, shelf, also, mcpMantis, switchA] { ctx.insert(fit) }
    try ctx.save()

    // 1. Parse keeps hide lines only.
    let parsed = FitsInbox.parse("""
        {"myRepo":"kika/Karvel","repo":"guoyingtao/mantis","action":"hide"}
        not json
        {"myRepo":"","repo":"x/also"}
        {"myRepo":"kika/Karvel","repo":"x/also","action":"show"}

        {"myRepo":"kika/Karvel","repo":"x/also"}
        """)
    check("parse keeps the hide lines (no action means hide)", parsed.count == 2 && parsed[1].repo == "x/also")

    // 2. Drain: her repo by owner/name and the fit by its key, any case, link
    //    or owner/name; only that repo's fit; no labelled backup (review A5:
    //    restore cannot undo a hide, Show Hidden Fits does).
    write([#"{"myRepo":"KIKA/karvel","repo":"GuoYingTao/Mantis","action":"hide","name":"Mantis"}"#,
           #"{"myRepo":"kika/Karvel","repo":"https://github.com/x/also.git","action":"hide"}"#,
           #"{"myRepo":"kika/Karvel","repo":"x/also","action":"hide"}"#,
           #"{"myRepo":"kika/Karvel","repo":"x/no-longer-a-fit","action":"hide"}"#,
           #"{"myRepo":"kika/Localpen","repo":"x/also","action":"hide"}"#])
    let hid = FitsInbox.drain(in: ctx)
    check("two fits hidden", hid == 2)
    check("the app's own hidden flag is set", mantis.isHidden && also.isHidden)
    check("New stays as the app's Hide leaves it", mantis.isNew)
    check("other fits and other repos' fits untouched", !shelf.isHidden && !mcpMantis.isHidden && !switchA.isHidden)
    check("no labelled backup for a hide", labelledBackups().isEmpty)
    check("the backup carries the fits", ProjectFitsService.latestSnapshot.first { $0.fullName == "kika/Karvel" }?
        .fits.first { $0.repo == "guoyingtao/mantis" }?.isHidden == true)
    let left = (try? String(contentsOf: FitsInbox.fileURL, encoding: .utf8)) ?? ""
    check("a line for a repo not under My Repos stays", left.contains("Localpen") && !left.contains("mantis")
          && !left.contains("no-longer-a-fit"))
    let reading = (try? FileManager.default.contentsOfDirectory(atPath: work.path))?.filter { $0.hasSuffix(".reading") } ?? []
    check("nothing left being read", reading.isEmpty)

    // 3. Again: nothing to hide, no new backup; once the repo is added it applies.
    check("second drain hides nothing", FitsInbox.drain(in: ctx) == 0 && labelledBackups().isEmpty)
    let localpen = MyRepo(fullName: "kika/Localpen", githubURL: "https://github.com/kika/Localpen", sortIndex: 2)
    ctx.insert(localpen)
    let lpAlso = RepoFit(myRepoID: localpen.id, repoKey: "x/also", rank: 0, why: "", isNew: false, isHidden: false)
    ctx.insert(lpAlso)
    try ctx.save()
    check("line applied once the repo is under My Repos", FitsInbox.drain(in: ctx) == 1 && lpAlso.isHidden)
    check("inbox gone when all applied", !FileManager.default.fileExists(atPath: FitsInbox.fileURL.path))

    // 4. A failed save keeps the lines for next time and the fits shown.
    write([#"{"myRepo":"kika/mcpock","repo":"a/claude-mcp-switch","action":"hide"}"#])
    shelf.why = "an unsaved edit of hers"
    CatalogSave.failureForTesting = NSError(domain: "test", code: 1)
    check("failed save hides nothing", FitsInbox.drain(in: ctx) == 0 && !switchA.isHidden)
    check("a failed save leaves her other edits", shelf.why == "an unsaved edit of hers")
    CatalogSave.failureForTesting = nil
    check("kept lines apply on the next drain", FitsInbox.drain(in: ctx) == 1 && switchA.isHidden)

    // 5. A leftover .reading file (a crash mid-drain) is read.
    let tail = work.appendingPathComponent("fits-inbox.tail.reading")
    try (#"{"myRepo":"kika/mcpock","repo":"guoyingtao/mantis","action":"hide"}"# + "\n")
        .write(to: tail, atomically: true, encoding: .utf8)
    check("a leftover .reading file is read", FitsInbox.drain(in: ctx) == 1 && mcpMantis.isHidden
          && !FileManager.default.fileExists(atPath: tail.path))

    // 5b. Review D1: a line that cannot be used is moved to the rejected file,
    //     never deleted; the same line is not appended twice.
    let probeRepo = MyRepo(fullName: "kika/probe", githubURL: "https://github.com/kika/probe", sortIndex: 3)
    ctx.insert(probeRepo)
    let zed = RepoFit(myRepoID: probeRepo.id, repoKey: "neworg/zed", rank: 0, why: "", isNew: false, isHidden: false)
    let twinA = RepoFit(myRepoID: probeRepo.id, repoKey: "one/twin", rank: 1, why: "", isNew: false, isHidden: false)
    let twinB = RepoFit(myRepoID: probeRepo.id, repoKey: "two/twin", rank: 2, why: "", isNew: false, isHidden: false)
    let p1 = RepoFit(myRepoID: probeRepo.id, repoKey: "p/one", rank: 3, why: "", isNew: false, isHidden: false)
    let p2 = RepoFit(myRepoID: probeRepo.id, repoKey: "p/two", rank: 4, why: "", isNew: false, isHidden: false)
    let p3 = RepoFit(myRepoID: probeRepo.id, repoKey: "p/three", rank: 5, why: "", isNew: false, isHidden: false)
    for fit in [zed, twinA, twinB, p1, p2, p3] { ctx.insert(fit) }
    try ctx.save()
    let rejectedFile = work.appendingPathComponent("fits-inbox.rejected.jsonl")
    let broken = #"{"myRepo":"kika/probe","repos":["p/one"]}"#
    let showLine = #"{"myRepo":"kika/probe","repo":"p/one","action":"show"}"#
    write([#"{"myRepo":"kika/probe","repo":"p/one","action":"hide"}"#, broken, "not json at all", showLine])
    check("good line applied beside broken ones", FitsInbox.drain(in: ctx) == 1 && p1.isHidden)
    var rejectedText = (try? String(contentsOf: rejectedFile, encoding: .utf8)) ?? ""
    check("broken lines moved to the rejected file",
          rejectedText.contains(broken) && rejectedText.contains("not json at all") && rejectedText.contains(showLine))
    check("inbox gone, nothing lost", !FileManager.default.fileExists(atPath: FitsInbox.fileURL.path))
    write([broken])
    _ = FitsInbox.drain(in: ctx)
    rejectedText = (try? String(contentsOf: rejectedFile, encoding: .utf8)) ?? ""
    check("rejected file is appended to, no repeat of a line",
          rejectedText.components(separatedBy: broken).count == 2 && rejectedText.contains("not json at all"))

    // 5c. Review: a half-written last line is kept, not parsed, not lost.
    let growing = work.appendingPathComponent("fits-inbox.growing.reading")
    try (#"{"myRepo":"kika/probe","repo":"p/two"}"# + "\n" + #"{"myRepo":"kika/probe","re"#)
        .write(to: growing, atomically: true, encoding: .utf8)
    let rejectedBefore = (try? String(contentsOf: rejectedFile, encoding: .utf8)) ?? ""
    check("lines before the half line apply", FitsInbox.drain(in: ctx) == 1 && p2.isHidden)
    check("the half line is not rejected", ((try? String(contentsOf: rejectedFile, encoding: .utf8)) ?? "") == rejectedBefore)
    check("the file with the half line stays", FileManager.default.fileExists(atPath: growing.path))
    let handle = try FileHandle(forWritingTo: growing)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data((#"po":"p/three"}"# + "\n").utf8))
    try handle.close()
    check("finished line applies", FitsInbox.drain(in: ctx) == 1 && p3.isHidden)
    check("file removed once finished", !FileManager.default.fileExists(atPath: growing.path))
    let stale = work.appendingPathComponent("fits-inbox.stale.reading")
    try #"{"myRepo":"kika/probe","re"#.write(to: stale, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600)], ofItemAtPath: stale.path)
    _ = FitsInbox.drain(in: ctx)
    check("an old unfinished line is rejected, file removed",
          ((try? String(contentsOf: rejectedFile, encoding: .utf8)) ?? "").contains(#"{"myRepo":"kika/probe","re"#)
          && !FileManager.default.fileExists(atPath: stale.path))

    // 5d. Review: after a cleanup that failed, nothing doubles.
    let again = work.appendingPathComponent("fits-inbox.again.reading")
    let waiting = #"{"action":"hide","myRepo":"kika/NotYet","repo":"x/q"}"#
    try (waiting + "\n").write(to: again, atomically: true, encoding: .utf8)
    write([waiting])
    _ = FitsInbox.drain(in: ctx)
    var inboxText = (try? String(contentsOf: FitsInbox.fileURL, encoding: .utf8)) ?? ""
    check("a leftover plus the same line in the inbox gives one line",
          inboxText.components(separatedBy: "NotYet").count == 2 && !FileManager.default.fileExists(atPath: again.path))
    try (waiting + "\n").write(to: again, atomically: true, encoding: .utf8)
    _ = FitsInbox.drain(in: ctx)
    inboxText = (try? String(contentsOf: FitsInbox.fileURL, encoding: .utf8)) ?? ""
    check("a repeated pass over the same file adds no copy", inboxText.components(separatedBy: "NotYet").count == 2)

    // 5e. P4: nothing changed since a pass that left only waiting lines: the
    //     inbox is not renamed and rewritten, until it or My Repos changes.
    func fileNumber() -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: FitsInbox.fileURL.path))?[.systemFileNumber] as? Int
    }
    _ = FitsInbox.drain(in: ctx)
    let before = fileNumber()
    check("a waiting line is in the inbox", before != nil)
    check("an idle pass hides nothing", FitsInbox.drain(in: ctx) == 0 && FitsInbox.drain(in: ctx) == 0)
    check("the idle pass left the file alone", fileNumber() == before)
    let notYet = MyRepo(fullName: "kika/NotYet", githubURL: "https://github.com/kika/NotYet", sortIndex: 4)
    ctx.insert(notYet)
    let q = RepoFit(myRepoID: notYet.id, repoKey: "x/q", rank: 0, why: "", isNew: false, isHidden: false)
    ctx.insert(q)
    try ctx.save()
    check("a changed My Repos list is read again", FitsInbox.drain(in: ctx) == 1 && q.isHidden)

    // 5f. A renamed repo: the fit by its name when it is the only one with it
    //     in that repo, her repo by its name when only one has it.
    let twinC = RepoFit(myRepoID: probeRepo.id, repoKey: "three/other", rank: 6, why: "", isNew: false, isHidden: false)
    ctx.insert(twinC)
    try ctx.save()
    write([#"{"myRepo":"oldkika/probe","repo":"oldorg/zed","action":"hide"}"#,
           #"{"myRepo":"kika/probe","repo":"gone/twin","action":"hide"}"#])
    check("renamed repo and renamed fit found by name", FitsInbox.drain(in: ctx) == 1 && zed.isHidden)
    check("two fits with that name: nothing hidden", !twinA.isHidden && !twinB.isHidden && !twinC.isHidden)
    check("the line for the shared name waits (review C, M25)",
          FitsInbox.parse((try? String(contentsOf: FitsInbox.fileURL, encoding: .utf8)) ?? "").contains { $0.repo == "gone/twin" })
    // Second look (1): the wait ends when one twin goes (a fits run drops
    // it), without a restart: the quiet pass must see fit changes.
    check("a quiet pass while it waits hides nothing", FitsInbox.drain(in: ctx) == 0 && !twinA.isHidden)
    ctx.delete(twinB)
    try ctx.save()
    check("one twin gone: the waiting line applies", FitsInbox.drain(in: ctx) == 1 && twinA.isHidden)
    // Second look 7: a future date (the clock stepped back mid-write) holds
    // the last line for the grace from when it was first seen, then lets it
    // go (before review C it was held forever, after it never).
    let futureTail = Data("{}\n{\"x\":\"\(UUID().uuidString)\"".utf8)
    let seenAt = Date()
    check("a future-dated last line is held at first sight",
          FitsInbox.finishedText(futureTail, modified: Date(timeIntervalSinceNow: 3600)).held)
    check("and still within the grace",
          InboxText.finishedText(futureTail, modified: Date(timeIntervalSinceNow: 3600), now: seenAt.addingTimeInterval(30)).held)
    check("then it counts as finished (review C, M26: never forever)",
          !InboxText.finishedText(futureTail, modified: Date(timeIntervalSinceNow: 3600),
                                  now: seenAt.addingTimeInterval(InboxText.unfinishedLineGrace + 1)).held)
    try? FileManager.default.removeItem(at: FitsInbox.fileURL)

    // 6. Show in the app undoes it, and a later run keeps it hidden until then.
    ProjectFitsService.setHidden(false, repoKey: "guoyingtao/mantis", repoID: karvel.id, in: ctx)
    check("the app's Show brings it back", !mantis.isHidden)
}

MainActor.assumeIsolated {
    do { try run() } catch { check("setup: \(error)", false) }
}
try? FileManager.default.removeItem(at: work)
exit(failures == 0 ? 0 : 1)
