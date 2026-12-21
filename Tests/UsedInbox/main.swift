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
CatalogBackupService.backupsDirectoryOverride = work.appendingPathComponent("backups")
UsedInbox.fileOverride = work.appendingPathComponent("used-inbox.jsonl")

@MainActor
func makeContext() throws -> ModelContext {
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = try ModelContainer(for: ToolProject.self, CatalogFolder.self, MyRepo.self, RepoFit.self,
                                       configurations: config)
    return ModelContext(container)
}

func write(_ lines: [String]) {
    try! (lines.joined(separator: "\n") + "\n").write(to: UsedInbox.fileURL, atomically: true, encoding: .utf8)
}

func fetchAll(_ ctx: ModelContext) -> [ToolProject] {
    (try? ctx.fetch(FetchDescriptor<ToolProject>(sortBy: [SortDescriptor(\.name)]))) ?? []
}

@MainActor
func run() throws {
    let ctx = try makeContext()
    let lotion = ToolProject(name: "lotion", githubURL: "https://github.com/fayazara/Lotion")
    let mark = ToolProject(name: "mark", githubURL: "https://github.com/vinny380/mark.git")
    ctx.insert(lotion)
    ctx.insert(mark)
    try ctx.save()

    // 1. Parse skips broken and empty lines.
    let parsed = UsedInbox.parse("""
        {"repo":"fayazara/lotion","project":"Localpen","what":"folding"}
        not json
        {"repo":"","project":"Localpen"}

        {"repo":"https://github.com/vinny380/mark","project":"Localpen"}
        """)
    check("parse keeps the good lines only", parsed.count == 2 && parsed[0].what == "folding")
    // The skill's lines say "kind" (code or idea) since 21 Dec: read as before.
    let withKind = UsedInbox.parse(#"{"repo":"fayazara/lotion","project":"Localpen","what":"the layout","kind":"idea","at":"2026-12-21T10:00:00Z"}"#)
    check("a line with kind and at is read", withKind.count == 1 && withKind[0].what == "the layout")

    // 2. Drain: matched by GitHub key (any case, URL or owner/name), once per project.
    write([#"{"repo":"FAYAZARA/lotion","project":"Localpen"}"#,
           #"{"repo":"fayazara/lotion","project":"localpen"}"#,
           #"{"repo":"https://github.com/vinny380/mark","project":"Localpen"}"#,
           #"{"repo":"x/not-on-shelf","project":"Localpen"}"#])
    let added = UsedInbox.drain(in: ctx)
    check("two marks added", added == 2)
    check("lotion reshelfed in Localpen once", lotion.usedIn == ["Localpen"])
    check("mark matched through its .git link", mark.isUsed(in: "localpen"))
    let left = (try? String(contentsOf: UsedInbox.fileURL, encoding: .utf8)) ?? ""
    check("a line for a repo not on the shelf stays", left.contains("not-on-shelf") && !left.contains("lotion"))
    let reading = (try? FileManager.default.contentsOfDirectory(atPath: work.path))?.filter { $0.hasSuffix(".reading") } ?? []
    check("nothing left being read", reading.isEmpty)

    // 3. Draining again changes nothing; once the repo is shelved it applies.
    check("second drain adds nothing", UsedInbox.drain(in: ctx) == 0)
    let late = ToolProject(name: "not-on-shelf", githubURL: "https://github.com/x/not-on-shelf")
    ctx.insert(late)
    try ctx.save()
    check("line applied once the repo is on the shelf", UsedInbox.drain(in: ctx) == 1 && late.usedIn == ["Localpen"])
    check("inbox gone when all applied", !FileManager.default.fileExists(atPath: UsedInbox.fileURL.path))

    // 4. A failed save keeps the lines for next time and the marks off.
    write([#"{"repo":"fayazara/lotion","project":"Karvel"}"#])
    mark.notes = "an unsaved edit of hers"
    CatalogSave.failureForTesting = NSError(domain: "test", code: 1)
    check("failed save applies nothing", UsedInbox.drain(in: ctx) == 0 && !lotion.isUsed(in: "Karvel"))
    check("a failed save takes back only its own marks (review)", mark.notes == "an unsaved edit of hers")
    CatalogSave.failureForTesting = nil
    check("kept lines apply on the next drain", UsedInbox.drain(in: ctx) == 1 && lotion.isUsed(in: "Karvel"))

    // 4b. Review: a line appended to the renamed file after it was read is
    //     not lost. Simulated: a .reading file that grows during apply is
    //     hard to time, so check the tail logic through a leftover file.
    let tailFile = work.appendingPathComponent("used-inbox.tail.reading")
    try (#"{"repo":"vinny380/mark","project":"Karvel"}"# + "\n").write(to: tailFile, atomically: true, encoding: .utf8)
    check("a leftover .reading file is read", UsedInbox.drain(in: ctx) == 1 && mark.isUsed(in: "Karvel")
          && !FileManager.default.fileExists(atPath: tailFile.path))

    let probe = ToolProject(name: "probe", githubURL: "https://github.com/p/probe")
    ctx.insert(probe)
    try ctx.save()
    // 4c. Review D1: a line that cannot be used is moved to the rejected
    //     file, never deleted; the same line is not appended twice.
    let rejectedFile = work.appendingPathComponent("used-inbox.rejected.jsonl")
    let broken = #"{"repo":"a/b","projects":["Localpen"]}"#
    write([#"{"repo":"p/probe","project":"R1"}"#, broken, "not json at all", #"{"repo":"","project":"x"}"#])
    check("good line applied beside broken ones", UsedInbox.drain(in: ctx) == 1 && probe.isUsed(in: "R1"))
    var rejectedText = (try? String(contentsOf: rejectedFile, encoding: .utf8)) ?? ""
    check("broken lines moved to the rejected file",
          rejectedText.contains(broken) && rejectedText.contains("not json at all")
          && rejectedText.contains(#""repo":"""#) && !rejectedText.contains("R1"))
    check("inbox gone, nothing lost", !FileManager.default.fileExists(atPath: UsedInbox.fileURL.path))
    write([broken])
    _ = UsedInbox.drain(in: ctx)
    rejectedText = (try? String(contentsOf: rejectedFile, encoding: .utf8)) ?? ""
    check("rejected file is appended to, no repeat of a line",
          rejectedText.components(separatedBy: broken).count == 2 && rejectedText.contains("not json at all"))

    // 4d. Review: a half-written last line is put back (kept), not parsed, not lost.
    let growing = work.appendingPathComponent("used-inbox.growing.reading")
    try (#"{"repo":"p/probe","project":"R2"}"# + "\n" + #"{"repo":"p/probe","proj"#)
        .write(to: growing, atomically: true, encoding: .utf8)
    let rejectedBefore = (try? String(contentsOf: rejectedFile, encoding: .utf8)) ?? ""
    check("lines before the half line apply", UsedInbox.drain(in: ctx) == 1 && probe.isUsed(in: "R2"))
    check("the half line is not rejected", ((try? String(contentsOf: rejectedFile, encoding: .utf8)) ?? "") == rejectedBefore)
    check("the file with the half line stays", FileManager.default.fileExists(atPath: growing.path))
    let handle = try FileHandle(forWritingTo: growing)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data((#"ect":"R3"}"# + "\n").utf8))
    try handle.close()
    check("finished line applies, R2 not doubled", UsedInbox.drain(in: ctx) == 1 && probe.isUsed(in: "R3")
          && probe.usedIn.filter { $0 == "R2" }.count == 1)
    check("file removed once finished", !FileManager.default.fileExists(atPath: growing.path))
    // An old unfinished line is a broken line: it goes to the rejected file.
    let stale = work.appendingPathComponent("used-inbox.stale.reading")
    try #"{"repo":"x/y","proj"#.write(to: stale, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600)], ofItemAtPath: stale.path)
    _ = UsedInbox.drain(in: ctx)
    check("an old unfinished line is rejected, file removed",
          ((try? String(contentsOf: rejectedFile, encoding: .utf8)) ?? "").contains(#"{"repo":"x/y","proj"#)
          && !FileManager.default.fileExists(atPath: stale.path))

    // Review C (M26): a file dated in the future does not hold its last line forever.
    // Second look 7: held for the grace from first sight, then let go.
    let futureData = Data("{\"a\":1}\n{\"b\":\"\(UUID().uuidString)\"".utf8)
    let firstLook = Date()
    check("a future date holds the unfinished line at first", UsedInbox.finishedText(futureData,
          modified: Date(timeIntervalSinceNow: 3600)).held)
    check("a future date does not hold the unfinished line past the grace", !InboxText.finishedText(futureData,
          modified: Date(timeIntervalSinceNow: 3600), now: firstLook.addingTimeInterval(InboxText.unfinishedLineGrace + 1)).held)
    let young = UsedInbox.finishedText(Data("{\"a\":1}\n{\"b\"".utf8), modified: Date(timeIntervalSinceNow: -5))
    check("a line written seconds ago is still held", young.held)


    // 4e. Review: after a cleanup that failed (the .reading file is still
    //     there and its lines are already back in the inbox) nothing doubles.
    let again = work.appendingPathComponent("used-inbox.again.reading")
    let waiting = #"{"project":"Localpen","repo":"y/waits"}"#
    try (waiting + "\n").write(to: again, atomically: true, encoding: .utf8)
    write([waiting])
    _ = UsedInbox.drain(in: ctx)
    var inboxText = (try? String(contentsOf: UsedInbox.fileURL, encoding: .utf8)) ?? ""
    check("a leftover plus the same line in the inbox gives one line",
          inboxText.components(separatedBy: "waits").count == 2 && !FileManager.default.fileExists(atPath: again.path))
    try (waiting + "\n").write(to: again, atomically: true, encoding: .utf8)
    _ = UsedInbox.drain(in: ctx)
    inboxText = (try? String(contentsOf: UsedInbox.fileURL, encoding: .utf8)) ?? ""
    check("a repeated pass over the same file adds no copy", inboxText.components(separatedBy: "waits").count == 2)

    // 4f. P4: nothing changed since a pass that left only waiting lines: the
    //     inbox is not renamed and rewritten (same file), until it changes.
    func fileNumber() -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: UsedInbox.fileURL.path))?[.systemFileNumber] as? Int
    }
    _ = UsedInbox.drain(in: ctx)   // settles on a pass that leaves only the waiting line
    let before = fileNumber()
    check("a waiting line is in the inbox", before != nil)
    check("an idle pass adds nothing", UsedInbox.drain(in: ctx) == 0 && UsedInbox.drain(in: ctx) == 0)
    check("the idle pass left the file alone", fileNumber() == before)
    let handle2 = try FileHandle(forWritingTo: UsedInbox.fileURL)
    try handle2.seekToEnd()
    try handle2.write(contentsOf: Data((#"{"repo":"p/probe","project":"R4"}"# + "\n").utf8))
    try handle2.close()
    check("a changed inbox is read again", UsedInbox.drain(in: ctx) == 1 && probe.isUsed(in: "R4"))
    let waitsRepo = ToolProject(name: "waits", githubURL: "https://github.com/y/waits")
    ctx.insert(waitsRepo)
    try ctx.save()
    check("a changed shelf is read again", UsedInbox.drain(in: ctx) == 1 && waitsRepo.isUsed(in: "Localpen"))

    // 4g. A repo renamed on GitHub: found by its name when only one shelf repo has it.
    let renamed = ToolProject(name: "zed", githubURL: "https://github.com/neworg/zed")
    let twinA = ToolProject(name: "twin", githubURL: "https://github.com/one/twin")
    let twinB = ToolProject(name: "twin", githubURL: "https://github.com/two/twin")
    ctx.insert(renamed)
    ctx.insert(twinA)
    ctx.insert(twinB)
    try ctx.save()
    write([#"{"repo":"oldorg/zed","project":"Rn"}"#, #"{"repo":"gone/twin","project":"Rn"}"#])
    check("a renamed repo gets its mark", UsedInbox.drain(in: ctx) == 1 && renamed.isUsed(in: "Rn"))
    check("two shelf repos with that name: the line waits",
          !twinA.isUsed(in: "Rn") && !twinB.isUsed(in: "Rn")
          && ((try? String(contentsOf: UsedInbox.fileURL, encoding: .utf8)) ?? "").contains("gone"))
    try? FileManager.default.removeItem(at: UsedInbox.fileURL)

    // 5. Backups carry the UI mark and Reshelfed in; older files leave them alone.
    lotion.likesUI = true
    let dto = CatalogProjectDTO(lotion)
    check("export has both", dto.likesUI == true && dto.usedIn == ["Localpen", "Karvel"])
    let rebuilt = dto.makeToolProject()
    check("restore rebuilds both", rebuilt.likesUI && rebuilt.usedIn == ["Localpen", "Karvel"])
    var old = dto
    old.likesUI = nil
    old.usedIn = nil
    let other = ToolProject(name: "lotion", githubURL: lotion.githubURL)
    other.likesUI = true
    other.usedIn = ["Sipple"]
    old.apply(to: other)
    check("an older file keeps marks made here", other.likesUI && other.usedIn == ["Sipple"])
    var monday = dto
    monday.usedIn = []
    monday.apply(to: other)
    check("importing an export made before a record keeps the record (review)", other.usedIn == ["Sipple"])
    monday.usedIn = ["Localpen"]
    monday.apply(to: other)
    check("import joins Reshelfed in, any case once", other.usedIn == ["Sipple", "Localpen"])
    var changed = dto
    changed.likesUI = false
    check("put-back sees a UI mark change", changed.putBackDiffers(from: lotion))
    changed.applyPutBack(to: other)
    check("put-back restores the marks", !other.likesUI && other.usedIn == ["Localpen", "Karvel"])
    let data = try JSONEncoder().encode([dto])
    let json = String(decoding: data, as: UTF8.self)
    check("JSON keys", json.contains("\"likesUI\":true") && json.contains("\"usedIn\""))
    let legacy = try JSONDecoder().decode(CatalogProjectDTO.self, from: Data("""
        {"id":"\(UUID().uuidString)","name":"x","shortDescription":"","longDescription":"","githubURL":"",
         "websiteURL":"","category":"","status":"collector","license":"","stars":"","tags":[],"useCases":[],
         "notes":"","fitScore":0,"addedDate":0,"isLocalFirst":false,"isSelfHosted":false}
        """.utf8))
    check("an older backup still reads", legacy.likesUI == nil && legacy.makeToolProject().usedIn.isEmpty)

    // 6. Remove Duplicate Repos keeps both marks.
    let keeper = ToolProject(name: "dup", githubURL: "https://github.com/a/dup")
    keeper.usedIn = ["Localpen"]
    let victim = ToolProject(name: "dup", githubURL: "https://github.com/a/dup")
    victim.likesUI = true
    victim.usedIn = ["localpen", "Sipple"]
    DuplicateMerge.merge(from: victim, into: keeper)
    check("merge keeps the UI mark and joins projects", keeper.likesUI && keeper.usedIn == ["Localpen", "Sipple"])

    // Review C (M30): a hand-written line with only the repo's name matches
    // when exactly one shelf repo has that name.
    write([#"{"repo":"Lotion","project":"BareName"}"#])
    check("a bare repo name matches its one repo", UsedInbox.drain(in: ctx) == 1 && lotion.isUsed(in: "BareName"))
    try? FileManager.default.removeItem(at: UsedInbox.fileURL)

    // Review C (M4 D-P3): while a line waits and nothing changed, a pass does
    // not read the catalog; a saved add, an unsaved add and a saved link edit
    // still apply the line at once.
    write([#"{"repo":"later/one","project":"Waits"}"#])
    UsedInbox.drain(in: ctx)
    let reads = UsedInbox.catalogReads
    UsedInbox.drain(in: ctx)
    UsedInbox.drain(in: ctx)
    check("a quiet pass reads no catalog", UsedInbox.catalogReads == reads)
    let one = ToolProject(name: "one", githubURL: "https://github.com/later/one")
    ctx.insert(one)
    CatalogSave.save(ctx)
    check("a saved add applies the waiting line", UsedInbox.drain(in: ctx) == 1 && one.isUsed(in: "Waits"))
    write([#"{"repo":"later/two","project":"Waits"}"#])
    UsedInbox.drain(in: ctx)
    let two = ToolProject(name: "two", githubURL: "https://github.com/later/two")
    ctx.insert(two)
    check("an unsaved add applies the waiting line", UsedInbox.drain(in: ctx) == 1 && two.isUsed(in: "Waits"))
    write([#"{"repo":"later/three","project":"Waits"}"#])
    UsedInbox.drain(in: ctx)
    UsedInbox.drain(in: ctx)
    mark.githubURL = "https://github.com/later/three"
    CatalogSave.save(ctx)
    check("a saved link edit applies the waiting line", UsedInbox.drain(in: ctx) == 1 && mark.isUsed(in: "Waits"))
    write([#"{"repo":"later/four","project":"Waits"}"#])
    UsedInbox.drain(in: ctx)
    mark.notes = "a shelf note"
    CatalogSave.save(ctx)
    let readsBefore = UsedInbox.catalogReads
    UsedInbox.drain(in: ctx)
    let after = UsedInbox.catalogReads
    UsedInbox.drain(in: ctx)
    check("a save that adds no key reads once, then rests", after == readsBefore + 1 && UsedInbox.catalogReads == after)
    try? FileManager.default.removeItem(at: UsedInbox.fileURL)
}

MainActor.assumeIsolated {
    do { try run() } catch { check("setup: \(error)", false) }
}
try? FileManager.default.removeItem(at: work)
exit(failures == 0 ? 0 : 1)
