import Foundation
import SwiftData

// Clone index and half-written clones. Real git repos in a temp folder: a local
// "upstream" repo is cloned into a fake clone root, then origin is pointed at a
// github.com URL (git never contacts it). Nothing here touches ~/reshelf.

setvbuf(stdout, nil, _IONBF, 0)
setenv("GIT_CONFIG_GLOBAL", "/dev/null", 1)
setenv("GIT_CONFIG_NOSYSTEM", "1", 1)
for key in ["GIT_AUTHOR_NAME", "GIT_COMMITTER_NAME"] { setenv(key, "Test", 1) }
for key in ["GIT_AUTHOR_EMAIL", "GIT_COMMITTER_EMAIL"] { setenv(key, "test@example.invalid", 1) }

let fm = FileManager.default
let base = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("reshelf-clone-index-\(UUID().uuidString)")
let root = base.appendingPathComponent("clone-root")
try fm.createDirectory(at: root, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: base) }

// The clone root for CloneLocation.rootURL, in the argument domain: volatile
// (never written to disk) and read before the app's saved preference.
UserDefaults.standard.setVolatileDomain([CloneLocation.storageKey: root.path],
                                        forName: UserDefaults.argumentDomain)

// Nothing this group removes goes to the user's Trash (second look 8).
let groupTrash = base.appendingPathComponent("group-trash")
try fm.createDirectory(at: groupTrash, withIntermediateDirectories: true)
CatalogCloneService.trash = { try fm.moveItem(at: $0, to: groupTrash.appendingPathComponent(UUID().uuidString)) }

struct TestFailure: Error, CustomStringConvertible { let description: String }

@discardableResult
func git(_ arguments: [String], in dir: URL) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    process.arguments = arguments
    process.currentDirectoryURL = dir
    let out = Pipe()
    process.standardOutput = out
    process.standardError = Pipe()
    try process.run()
    let data = out.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        throw TestFailure(description: "git \(arguments.joined(separator: " ")) failed")
    }
    return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}

let upstream = base.appendingPathComponent("upstream")
try fm.createDirectory(at: upstream, withIntermediateDirectories: true)
try git(["init", "-q", "-b", "main"], in: upstream)
try "hello\n".write(to: upstream.appendingPathComponent("README"), atomically: true, encoding: .utf8)
try git(["add", "."], in: upstream)
try git(["commit", "-q", "-m", "first"], in: upstream)

func markClone(_ dir: URL) throws {
    try "reshelf\n".write(to: CatalogCloneService.cloneMarkerURL(for: dir), atomically: true, encoding: .utf8)
}

/// A finished clone at `path` whose origin says github.com/<slug>.
@discardableResult
func finishedClone(_ path: String, slug: String) throws -> URL {
    let dir = root.appendingPathComponent(path)
    try fm.createDirectory(at: dir.deletingLastPathComponent(), withIntermediateDirectories: true)
    try git(["clone", "-q", upstream.path, dir.path], in: base)
    try git(["remote", "set-url", "origin", "https://github.com/\(slug).git"], in: dir)
    return dir
}

/// What a clone killed right after writing its config leaves: origin set, HEAD
/// pointing at a branch that was never written, no index.
@discardableResult
func partialClone(_ path: String, slug: String) throws -> URL {
    let dir = root.appendingPathComponent(path)
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    try git(["init", "-q", "-b", "main"], in: dir)
    try git(["remote", "add", "origin", "https://github.com/\(slug)"], in: dir)
    return dir
}

/// Same folder, ignoring /var vs /private/var and a trailing slash.
func same(_ a: URL?, _ b: URL) -> Bool {
    a?.resolvingSymlinksInPath().path == b.resolvingSymlinksInPath().path
}

func expect(_ condition: Bool, _ message: String) throws {
    if !condition { throw TestFailure(description: message) }
}

var failures = 0
@MainActor
func check(_ name: String, _ body: () async throws -> Void) async {
    do {
        try await body()
        print("PASS \(name)")
    } catch {
        failures += 1
        print("FAIL \(name): \(error)")
    }
}

var containers: [ModelContainer] = []
@MainActor
func project(_ url: String, category: String) throws -> ToolProject {
    let container = try ModelContainer(for: ToolProject.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    containers.append(container)
    let project = ToolProject(name: "test", githubURL: url, category: category)
    container.mainContext.insert(project)
    return project
}

// Layout used by the cases below.
let aiTool = try finishedClone("AI Agent/tool", slug: "kika/tool")
let fallback = try finishedClone("Media/kika-other", slug: "Kika/Other")
let packed = try finishedClone("CLI/packed", slug: "kika/packed")
try git(["pack-refs", "--all"], in: packed)
let detached = try finishedClone("CLI/detached", slug: "kika/detached")
try git(["checkout", "-q", "--detach", "HEAD"], in: detached)
for made in [aiTool, fallback, packed, detached] { try markClone(made) }
let unmarked = try finishedClone("Projects/mine", slug: "kika/mine")
let flat = try finishedClone("myproject", slug: "kika/myproject")
let renamed = try finishedClone("work/my-copy", slug: "kika/third")
let deep = try finishedClone("work/deep/fourth", slug: "kika/fourth")
let partial = try partialClone("Utility/partial", slug: "kika/partial")
let noIndex = try finishedClone("Utility/noindex", slug: "kika/noindex")
try fm.removeItem(at: noIndex.appendingPathComponent(".git/index"))

await check("c31e: clones at <root>/<Category>/<repo> and <owner>-<repo> are adopted") {
    let index = CatalogCloneService.scanCloneIndex(root: root)
    try expect(same(index["kika/tool"], aiTool), "repo-name layout")
    try expect(same(index["kika/other"], fallback), "owner-repo layout")
    try expect(index["kika/packed"] != nil, "packed refs")
    try expect(index["kika/detached"] != nil, "detached HEAD")
}

await check("c31e: checkouts elsewhere under the root are not adopted") {
    let index = CatalogCloneService.scanCloneIndex(root: root)
    try expect(index["kika/myproject"] == nil, "root-level working copy adopted: \(flat.path)")
    try expect(index["kika/third"] == nil, "folder named differently from its repo adopted: \(renamed.path)")
    try expect(index["kika/fourth"] == nil, "deeper checkout adopted: \(deep.path)")
}

await check("9ca4: a finished checkout without the marker is not a clone") {
    try expect(CloneLocation.isCustom, "test root is not a custom folder")
    let index = CatalogCloneService.scanCloneIndex(root: root)
    try expect(index["kika/mine"] == nil, "unmarked checkout adopted")
    try expect(!CatalogCloneService.hasCloneMarker(unmarked), "scan stamped a custom folder")
    let mine = try project("https://github.com/kika/mine", category: "Projects")
    try expect(!CatalogCloneService.isCloned(mine), "unmarked checkout shows Cloned")
    let fallbackName = root.appendingPathComponent("Projects/kika-mine")
    try expect(same(CatalogCloneService.destination(for: mine), fallbackName),
               "destination is the user's own checkout")
    do {
        try CatalogCloneService.removeClone(mine)
        throw TestFailure(description: "removeClone returned quietly")
    } catch let error as CatalogCloneService.CloneError {
        guard case .notCloned = error else { throw TestFailure(description: "got \(error)") }
    }
    try expect(fm.fileExists(atPath: unmarked.appendingPathComponent(".git").path),
               "Remove Local Clone touched the unmarked checkout")
}

await check("9ca4: the default-folder stamp marks layout clones only") {
    let legacyRoot = base.appendingPathComponent("legacy-root")
    let old = legacyRoot.appendingPathComponent("Utility/oldtool")
    try fm.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: true)
    try git(["clone", "-q", upstream.path, old.path], in: base)
    try git(["remote", "set-url", "origin", "https://github.com/kika/oldtool.git"], in: old)
    let otherName = legacyRoot.appendingPathComponent("work/my-copy")
    try fm.createDirectory(at: otherName.deletingLastPathComponent(), withIntermediateDirectories: true)
    try git(["clone", "-q", upstream.path, otherName.path], in: base)
    try git(["remote", "set-url", "origin", "https://github.com/kika/third.git"], in: otherName)
    try expect(CatalogCloneService.scanCloneIndex(root: legacyRoot)["kika/oldtool"] == nil,
               "unstamped legacy clone adopted before the stamp")
    try expect(CatalogCloneService.stampLegacyCloneMarkers(root: legacyRoot) == 1, "stamp count")
    try expect(CatalogCloneService.hasCloneMarker(old), "layout clone not marked")
    try expect(!CatalogCloneService.hasCloneMarker(otherName), "other name was marked")
    try expect(same(CatalogCloneService.scanCloneIndex(root: legacyRoot)["kika/oldtool"], old),
               "stamped clone not adopted")
}

await check("review 21 Dec: one scan stamps and lists the default folder's layout clones") {
    let onePass = base.appendingPathComponent("one-pass-root")
    let old = onePass.appendingPathComponent("Utility/onepass")
    try fm.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: true)
    try git(["clone", "-q", upstream.path, old.path], in: base)
    try git(["remote", "set-url", "origin", "https://github.com/kika/onepass.git"], in: old)
    let mine = onePass.appendingPathComponent("work/my-own")
    try fm.createDirectory(at: mine.deletingLastPathComponent(), withIntermediateDirectories: true)
    try git(["clone", "-q", upstream.path, mine.path], in: base)
    try git(["remote", "set-url", "origin", "https://github.com/kika/elsewhere.git"], in: mine)
    let index = CatalogCloneService.scanCloneIndex(root: onePass, stampingUnmarked: true)
    try expect(same(index["kika/onepass"], old), "layout clone not listed in the same scan")
    try expect(CatalogCloneService.hasCloneMarker(old), "layout clone not marked")
    try expect(index["kika/elsewhere"] == nil && !CatalogCloneService.hasCloneMarker(mine),
               "a folder named otherwise was listed or marked")
}

await check("90ef: a file where the clone would go is not deleted") {
    let blocked = try project("https://github.com/kika/plainfile", category: "Utility")
    let first = root.appendingPathComponent("Utility/plainfile")
    let file = root.appendingPathComponent("Utility/kika-plainfile")
    try fm.createDirectory(at: first, withIntermediateDirectories: true)
    try "occupied\n".write(to: first.appendingPathComponent("readme"), atomically: true, encoding: .utf8)
    try "not a repo\n".write(to: file, atomically: true, encoding: .utf8)
    try expect(same(CatalogCloneService.destination(for: blocked), file),
               "destination is not the file in the way")
    do {
        _ = try await CatalogCloneService.clone(blocked)
        throw TestFailure(description: "clone replaced the file")
    } catch let error as CatalogCloneService.CloneError {
        guard case .folderInUse = error else { throw TestFailure(description: "got \(error)") }
    }
    let text = try String(contentsOf: file, encoding: .utf8)
    try expect(text == "not a repo\n", "the file was deleted or changed: \(text)")
}

await check("3393: a custom clone folder is not rearranged by the category merge") {
    let kept = root.appendingPathComponent("Coding Agents/my-work/note.txt")
    try fm.createDirectory(at: kept.deletingLastPathComponent(), withIntermediateDirectories: true)
    try "keep\n".write(to: kept, atomically: true, encoding: .utf8)
    let moved = CatalogCloneService.mergeCategoryFolders(["Coding Agents": "AI / Agent"])
    try expect(moved == 0, "custom folder moved \(moved) entries")
    try expect(fm.fileExists(atPath: kept.path), "a non-clone folder was moved")
}

await check("a578: a clone that died midway is not counted as cloned") {
    let index = CatalogCloneService.scanCloneIndex(root: root)
    try expect(index["kika/partial"] == nil, "origin-only folder adopted")
    try expect(index["kika/noindex"] == nil, "clone without an index adopted")
    try expect(!CatalogCloneService.isFinishedCheckout(partial), "partial counts as finished")
    try expect(await !GitClient().headResolves(repositoryURL: partial), "partial HEAD resolves")
    try expect(CatalogCloneService.isFinishedCheckout(aiTool), "finished clone not finished")
    try expect(await GitClient().headResolves(repositoryURL: aiTool), "finished HEAD does not resolve")
}

await check("5689: the origin remote decides the clone, not the first github.com") {
    let config = """
    [core]
        comment = see github.com/other/decoy
    [remote "upstream"]
        url = https://github.com/decoy/repo.git
    [remote "origin"]
        url = git@github.com:Kika/Real.git
    """
    try expect(CatalogCloneService.originSlug(fromConfig: config) == "kika/real",
               "got \(CatalogCloneService.originSlug(fromConfig: config) ?? "nil")")
    let noOrigin = """
    [remote "upstream"]
        url = https://github.com/decoy/repo.git
    """
    try expect(CatalogCloneService.originSlug(fromConfig: noOrigin) == nil, "a non-origin remote was used")
}

await check("deec: an unborn branch is not trashed as a half-written clone") {
    let unborn = root.appendingPathComponent("Utility/unborn")
    try fm.createDirectory(at: unborn, withIntermediateDirectories: true)
    try git(["init", "-q", "-b", "main"], in: unborn)
    try git(["remote", "add", "origin", "https://github.com/kika/unborn.git"], in: unborn)
    try expect(!CatalogCloneService.isFinishedCheckout(unborn), "unborn counted as finished")
    try expect(!CatalogCloneService.isAbortedClone(unborn), "unborn counted as aborted")
    try expect(CatalogCloneService.isAbortedClone(noIndex), "a clone with no index is not aborted")
    let row = try project("https://github.com/kika/unborn", category: "Utility")
    do {
        _ = try await CatalogCloneService.clone(row)
        throw TestFailure(description: "clone replaced the unborn checkout")
    } catch let error as CatalogCloneService.CloneError {
        guard case .folderInUse = error else { throw TestFailure(description: "got \(error)") }
    }
    try expect(fm.fileExists(atPath: unborn.appendingPathComponent(".git").path),
               "the unborn checkout was trashed")
}

await check("deec: a clone whose objects arrived but whose checkout never ran is aborted") {
    let half = root.appendingPathComponent("Utility/halfdone")
    try fm.createDirectory(at: half.deletingLastPathComponent(), withIntermediateDirectories: true)
    try git(["clone", "-q", "--no-checkout", upstream.path, half.path], in: base)
    try git(["remote", "set-url", "origin", "https://github.com/kika/halfdone.git"], in: half)
    try? fm.removeItem(at: half.appendingPathComponent(".git/index"))
    try expect(!fm.fileExists(atPath: half.appendingPathComponent(".git/index").path), "index still there")
    try expect(!CatalogCloneService.hasCloneMarker(half), "marker present")
    try expect(CatalogCloneService.isAbortedClone(half), "half-done clone not aborted")
    try expect(!CatalogCloneService.isFinishedCheckout(half), "half-done clone counts as finished")
    try expect(CatalogCloneService.isLeftoverClone(half), "half-done clone is not a leftover")
    try expect(CatalogCloneService.scanCloneIndex(root: root)["kika/halfdone"] == nil,
               "index adopted a half-done clone")
    // Even with the marker written, the unfinished checkout stays out.
    try markClone(half)
    try expect(CatalogCloneService.scanCloneIndex(root: root)["kika/halfdone"] == nil,
               "index adopted a marked half-done clone")
    // The fresh git init case next to it stays not aborted.
    let fresh = root.appendingPathComponent("Utility/freshinit")
    try fm.createDirectory(at: fresh, withIntermediateDirectories: true)
    try git(["init", "-q", "-b", "main"], in: fresh)
    try git(["remote", "add", "origin", "https://github.com/kika/freshinit.git"], in: fresh)
    try expect(!CatalogCloneService.isAbortedClone(fresh), "fresh git init counts as aborted")
    try fm.removeItem(at: half.appendingPathComponent(".git/reshelf-clone"))
}

await check("b009: the default folder chosen by hand is not a custom folder") {
    let defaultPath = CloneLocation.defaultRootURL.path
    try expect(CloneLocation.isDefault(storedPath: nil), "nil")
    try expect(CloneLocation.isDefault(storedPath: "  "), "blank")
    try expect(CloneLocation.isDefault(storedPath: defaultPath), "default path")
    try expect(CloneLocation.isDefault(storedPath: defaultPath + "/"), "trailing slash")
    try expect(!CloneLocation.isDefault(storedPath: root.path), "custom root counts as default")
    UserDefaults.standard.setVolatileDomain([CloneLocation.storageKey: defaultPath],
                                            forName: UserDefaults.argumentDomain)
    defer {
        UserDefaults.standard.setVolatileDomain([CloneLocation.storageKey: root.path],
                                                forName: UserDefaults.argumentDomain)
    }
    try expect(!CloneLocation.isCustom, "default picked by hand counts as custom")
}

await check("b009: old clones in a custom folder are adopted only at a row's exact layout path") {
    let oldRoot = base.appendingPathComponent("old-custom-root")
    func oldClone(_ path: String, slug: String) throws -> URL {
        let dir = oldRoot.appendingPathComponent(path)
        try fm.createDirectory(at: dir.deletingLastPathComponent(), withIntermediateDirectories: true)
        try git(["clone", "-q", upstream.path, dir.path], in: base)
        try git(["remote", "set-url", "origin", "https://github.com/\(slug).git"], in: dir)
        return dir
    }
    let exact = try oldClone("AI Agent/alpha", slug: "kika/alpha")
    let fallbackName = try oldClone("CLI/kika-beta", slug: "kika/beta")
    let otherCategory = try oldClone("Media/gamma", slug: "kika/gamma")
    let notInCatalog = try oldClone("CLI/delta", slug: "kika/delta")
    let wrongOrigin = try oldClone("CLI/epsilon", slug: "someone/else")
    let rows = [
        try project("https://github.com/kika/alpha", category: "AI / Agent"),
        try project("https://github.com/kika/beta", category: "CLI"),
        try project("https://github.com/kika/gamma", category: "CLI"),
        try project("https://github.com/kika/epsilon", category: "CLI"),
    ]
    try expect(CatalogCloneService.adoptLegacyClones(rows, root: oldRoot) == 2, "adopt count")
    try expect(CatalogCloneService.hasCloneMarker(exact), "exact layout clone not adopted")
    try expect(CatalogCloneService.hasCloneMarker(fallbackName), "owner-repo clone not adopted")
    try expect(!CatalogCloneService.hasCloneMarker(otherCategory), "clone in another category adopted")
    try expect(!CatalogCloneService.hasCloneMarker(notInCatalog), "checkout of no row adopted")
    try expect(!CatalogCloneService.hasCloneMarker(wrongOrigin), "checkout of another repo adopted")
    let index = CatalogCloneService.scanCloneIndex(root: oldRoot)
    try expect(same(index["kika/alpha"], exact) && same(index["kika/beta"], fallbackName),
               "adopted clones not in the index")
    try expect(CatalogCloneService.adoptLegacyClones(rows, root: oldRoot) == 0, "second run adopted again")
}

await check("44fc: a clone reshelf started and that died before any objects is replaceable") {
    let started = root.appendingPathComponent("Utility/started")
    try fm.createDirectory(at: started, withIntermediateDirectories: true)
    try git(["init", "-q", "-b", "main"], in: started)
    try git(["remote", "add", "origin", "https://github.com/kika/started.git"], in: started)
    try expect(!CatalogCloneService.isLeftoverClone(started), "an unborn checkout counts as a leftover")
    let note = CatalogCloneService.cloneInProgressURL(for: started)
    try Data().write(to: note)
    try expect(CatalogCloneService.isLeftoverClone(started), "a started clone is not a leftover")
    try expect(CatalogCloneService.scanCloneIndex(root: root)["kika/started"] == nil, "a started clone is indexed")
    try expect(CatalogCloneService.isLeftoverClone(noIndex), "a clone with objects and no index is not a leftover")
    try expect(!CatalogCloneService.isLeftoverClone(aiTool), "a finished clone counts as a leftover")
    try fm.removeItem(at: note)
}

await check("layout names") {
    try expect(CatalogCloneService.isLayoutFolderName("Tool", forSlug: "kika/tool"), "repo, other case")
    try expect(CatalogCloneService.isLayoutFolderName("kika-tool", forSlug: "kika/tool"), "owner-repo")
    try expect(!CatalogCloneService.isLayoutFolderName("tool-fork", forSlug: "kika/tool"), "other name")
    try expect(!CatalogCloneService.isLayoutFolderName("tool", forSlug: "tool"), "bad slug")
}

await check("through the app paths: isCloned / destination / clone() adopt only finished layout clones") {
    guard same(CloneLocation.rootURL, root) else {
        throw TestFailure(description: "test clone root not in effect: \(CloneLocation.rootURL.path)")
    }
    CatalogCloneService.invalidateCloneIndex()
    let tool = try project("https://github.com/kika/tool", category: "AI / Agent")
    try expect(CatalogCloneService.isCloned(tool), "finished clone not cloned")
    let adopted = try await CatalogCloneService.clone(tool)
    try expect(same(adopted, aiTool), "clone() did not return the clone")

    let mine = try project("https://github.com/kika/myproject", category: "")
    try expect(!CatalogCloneService.isCloned(mine), "root-level working copy shows Cloned")

    let half = try project("https://github.com/kika/partial", category: "Utility")
    try expect(!CatalogCloneService.isCloned(half), "partial clone shows Cloned")
    // destination() still points at the partial folder, so clone() replaces
    // it (Trash + fresh clone) instead of cloning beside it.
    try expect(same(CatalogCloneService.destination(for: half), partial),
               "destination is not the partial folder")
}

await check("53d5: the async refresh fills the index and a newer invalidation wins") {
    CatalogCloneService.invalidateCloneIndex()
    await CatalogCloneService.refreshCloneIndex()
    let tool = try project("https://github.com/kika/tool", category: "AI Agent")
    try expect(CatalogCloneService.isCloned(tool), "refreshed index lacks the marked clone")
    let mine = try project("https://github.com/kika/myproject", category: "")
    try expect(!CatalogCloneService.isCloned(mine), "refreshed index lists an unmarked checkout")
    // A scan that began before an invalidation must not store its older result.
    async let slow: Bool = CatalogCloneService.refreshCloneIndex()
    CatalogCloneService.invalidateCloneIndex()
    _ = await slow
    try expect(CatalogCloneService.isCloned(tool), "lookup after a raced refresh finds nothing")
}

await check("local edits: a tracked change is noticed, untracked files and a clean clone are not") {
    CatalogCloneService.invalidateCloneIndex()
    let tool = try project("https://github.com/kika/tool", category: "AI Agent")
    try expect(await CatalogCloneService.hasLocalEdits(for: tool) == false, "clean clone shows local edits")
    try "scratch\n".write(to: aiTool.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)
    try expect(await CatalogCloneService.hasLocalEdits(for: tool) == false, "an untracked file counts as an edit")
    try "changed\n".write(to: aiTool.appendingPathComponent("README"), atomically: true, encoding: .utf8)
    try expect(await CloneEditsStore.shared.check(tool) == true, "a tracked edit is not noticed")
    try expect(CloneEditsStore.shared.edited.contains(tool.id), "the store does not remember it")
    try git(["checkout", "--", "README"], in: aiTool)
    await CloneEditsStore.shared.check(tool)
    try expect(!CloneEditsStore.shared.edited.contains(tool.id), "the mark stays after the edit is undone")
    let notCloned = try project("https://github.com/kika/nowhere", category: "CLI")
    try expect(await CatalogCloneService.hasLocalEdits(for: notCloned) == nil, "a repo with no clone has an answer")
}

await check("review C: a clone, a remove and a deleted folder update the index without a full rescan") {
    CatalogCloneService.invalidateCloneIndex()
    let tool = try project("https://github.com/kika/tool", category: "AI Agent")
    try expect(CatalogCloneService.isCloned(tool), "first lookup")
    let scans = CatalogCloneService.syncScans
    let made = try finishedClone("CLI/newone", slug: "kika/newone")
    try markClone(made)
    let newOne = try project("https://github.com/kika/newone", category: "CLI")
    CatalogCloneService.noteClone("kika/newone", at: made)          // as clone() does
    try expect(same(CatalogCloneService.existingClone(for: newOne), made), "a new clone is not listed")
    CatalogCloneService.noteClone("kika/newone", at: nil)           // as removeClone() does
    try expect(!CatalogCloneService.isCloned(newOne), "a removed clone is still listed")
    CatalogCloneService.noteClone("kika/newone", at: made)
    try fm.moveItem(at: made, to: base.appendingPathComponent("moved-away"))   // deleted in Finder
    try expect(!CatalogCloneService.isCloned(newOne), "a deleted folder is still listed")
    try expect(CatalogCloneService.isCloned(tool), "the other clones went missing")
    try expect(CatalogCloneService.syncScans == scans, "a lookup scanned the whole folder on the asking thread")
    // The background rescan agrees with the updated index.
    await CatalogCloneService.refreshCloneIndex()
    let fresh = CatalogCloneService.scanCloneIndex(root: root)
    try expect(fresh["kika/newone"] == nil && fresh["kika/tool"] != nil, "a fresh scan disagrees")
    try expect(!CatalogCloneService.isCloned(newOne) && CatalogCloneService.isCloned(tool), "index after the rescan")
    // With no index yet, a noted clone waits for the first scan, as before.
    CatalogCloneService.invalidateCloneIndex()
    CatalogCloneService.noteClone("kika/ghost", at: base)
    try expect(CatalogCloneService.scanCloneIndex(root: root)["kika/ghost"] == nil, "a note made up an index")
}

await check("second look 8: Clone and Remove Local Clone themselves update the index, no full rescan") {
    let testTrash = base.appendingPathComponent("test-trash")
    try fm.createDirectory(at: testTrash, withIntermediateDirectories: true)
    CatalogCloneService.trash = { try fm.moveItem(at: $0, to: testTrash.appendingPathComponent(UUID().uuidString)) }
    CatalogCloneService.remoteURL = { _, _ in upstream.path }
    defer {
        CatalogCloneService.remoteURL = { "https://github.com/\($0)/\($1)" }
    }
    await CatalogCloneService.refreshCloneIndex()
    let fresh = try project("https://github.com/kika/freshclone", category: "CLI")
    try expect(!CatalogCloneService.isCloned(fresh), "cloned before Clone")
    let scans = CatalogCloneService.syncScans
    let dest = try await CatalogCloneService.clone(fresh)
    try expect(dest.path == root.appendingPathComponent("CLI/freshclone").path, "cloned to \(dest.path)")
    try expect(CatalogCloneService.hasCloneMarker(dest), "no reshelf marker")
    try expect(same(CatalogCloneService.existingClone(for: fresh), dest), "Clone did not list it")
    try MainActor.assumeIsolated { try CatalogCloneService.removeClone(fresh) }
    try expect(!fm.fileExists(atPath: dest.path), "the folder is still there")
    try expect(((try? fm.contentsOfDirectory(atPath: testTrash.path)) ?? []).count == 1, "not in the (test) Trash")
    try expect(!CatalogCloneService.isCloned(fresh), "Remove Local Clone left it listed")
    try expect(CatalogCloneService.syncScans == scans, "a lookup scanned the whole folder on the asking thread")
}

await check("second look 6: a stale hit whose rescan finds the clone elsewhere redraws the rows") {
    await CatalogCloneService.refreshCloneIndex()
    let first = try finishedClone("CLI/healme", slug: "kika/healme")
    try markClone(first)
    let copy = try finishedClone("Media/healme", slug: "kika/healme")
    try markClone(copy)
    let heal = try project("https://github.com/kika/healme", category: "CLI")
    CatalogCloneService.noteClone("kika/healme", at: first)
    var redraws = 0
    let token = NotificationCenter.default.addObserver(forName: AppRefreshBus.notificationName, object: nil,
                                                       queue: nil) { _ in redraws += 1 }
    defer { NotificationCenter.default.removeObserver(token) }
    try fm.moveItem(at: first, to: base.appendingPathComponent("healme-gone"))   // deleted in Finder
    try expect(CatalogCloneService.existingClone(for: heal) == nil, "the stale hit was returned")
    for _ in 0..<40 where redraws == 0 { try await Task.sleep(nanoseconds: 50_000_000) }
    try expect(redraws > 0, "the rescan found the copy, but nothing redraws")
    try expect(same(CatalogCloneService.existingClone(for: heal), copy), "the copy is not listed")
    // A stale hit with no copy anywhere: the index already says so, no redraw.
    redraws = 0
    try fm.moveItem(at: copy, to: base.appendingPathComponent("healme-copy-gone"))
    try expect(CatalogCloneService.existingClone(for: heal) == nil, "the stale copy was returned")
    try await Task.sleep(nanoseconds: 500_000_000)
    try expect(redraws == 0, "a redraw with nothing new")
}

await check("review C: a return to the app redraws only when the clones changed") {
    _ = CatalogCloneService.scanCloneIndex(root: root)
    await CatalogCloneService.refreshCloneIndex()
    try expect(await CatalogCloneService.refreshCloneIndex() == false, "nothing changed, yet a redraw")
    let appeared = try finishedClone("CLI/appeared", slug: "kika/appeared")
    try markClone(appeared)
    try expect(await CatalogCloneService.refreshCloneIndex() == true, "a clone made outside reshelf, no redraw")
    try expect(await CatalogCloneService.refreshCloneIndex() == false, "the second return redraws again")
    try fm.moveItem(at: appeared, to: base.appendingPathComponent("appeared-gone"))
    try expect(await CatalogCloneService.refreshCloneIndex() == true, "a clone removed outside reshelf, no redraw")
}

await check("review C: flat clones are still tidied into their category, after one folder read") {
    let flatRoot = base.appendingPathComponent("flat-root")
    try fm.createDirectory(at: flatRoot, withIntermediateDirectories: true)
    func flatClone(_ name: String, slug: String) throws -> URL {
        let dir = flatRoot.appendingPathComponent(name)
        try git(["clone", "-q", upstream.path, dir.path], in: base)
        try git(["remote", "set-url", "origin", "https://github.com/\(slug).git"], in: dir)
        return dir
    }
    try flatClone("alpha", slug: "kika/alpha")
    try flatClone("kika-beta", slug: "kika/beta")
    try flatClone("gamma", slug: "someone/else")           // not this repo: stays
    let alpha = try project("https://github.com/kika/alpha", category: "CLI")
    let beta = try project("https://github.com/kika/beta", category: "Media")
    let gamma = try project("https://github.com/kika/gamma", category: "CLI")
    let none = try project("https://github.com/kika/nowhere", category: "CLI")
    let moved = CatalogCloneService.migrateFlatClones([alpha, beta, gamma, none], root: flatRoot)
    try expect(moved == 2, "moved \(moved), not 2")
    try expect(fm.fileExists(atPath: flatRoot.appendingPathComponent("CLI/alpha/.git").path), "alpha not in CLI")
    try expect(fm.fileExists(atPath: flatRoot.appendingPathComponent("Media/kika-beta/.git").path), "owner-repo name not in Media")
    try expect(fm.fileExists(atPath: flatRoot.appendingPathComponent("gamma/.git").path), "another repo's checkout moved")
    try expect(CatalogCloneService.migrateFlatClones([alpha, beta], root: flatRoot) == 0, "a second launch moves again")
    try expect(CatalogCloneService.migrateFlatClones([alpha], root: base.appendingPathComponent("no-such")) == 0, "a missing folder")
    // Second look 4: a folder named in another case was found before (APFS
    // ignores case), so it still is.
    try flatClone("Delta", slug: "kika/delta")
    let delta = try project("https://github.com/kika/delta", category: "CLI")
    try expect(CatalogCloneService.migrateFlatClones([delta], root: flatRoot) == 1, "a folder named in another case was skipped")
    try expect(fm.fileExists(atPath: flatRoot.appendingPathComponent("CLI/delta/.git").path), "Delta not in CLI")
}

if failures > 0 {
    print("\(failures) case(s) failed")
    exit(1)
}
