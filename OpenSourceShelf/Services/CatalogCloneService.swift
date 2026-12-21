import Foundation
import AppKit
import CoreServices
import Combine

/// Resolves the root folder where repositories are cloned. The user can override
/// it in Settings; otherwise it defaults to `~/reshelf/repos`. Stored as a
/// plain path in UserDefaults (the app is not sandboxed, so no security-scoped
/// bookmark is needed). Clones already in the old folder are not moved and no
/// longer count as clones; Settings says so when the folder changes.
enum CloneLocation {
    static let storageKey = "reshelf.cloneRootPath"

    /// Tests only: a temporary folder that stands in for ~/reshelf/repos.
    nonisolated(unsafe) static var defaultRootOverride: URL?

    static var defaultRootURL: URL {
        if let defaultRootOverride { return defaultRootOverride }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("reshelf", isDirectory: true)
            .appendingPathComponent("repos", isDirectory: true)
    }

    /// `true` when the user has chosen a folder other than the default. The
    /// default picked by hand in Settings is still the default.
    static var isCustom: Bool {
        !isDefault(storedPath: UserDefaults.standard.string(forKey: storageKey))
    }

    /// Whether a stored path (blank, or the default folder chosen by hand)
    /// stands for the default clone folder.
    static func isDefault(storedPath stored: String?) -> Bool {
        sameFolder(rootURL(forStoredPath: stored), defaultRootURL)
    }

    /// Same folder, ignoring a trailing slash, `..` and symlinks like /var.
    static func sameFolder(_ a: URL, _ b: URL) -> Bool {
        a.standardizedFileURL.resolvingSymlinksInPath().path
            == b.standardizedFileURL.resolvingSymlinksInPath().path
    }

    static var rootURL: URL {
        rootURL(forStoredPath: UserDefaults.standard.string(forKey: storageKey))
    }

    /// The clone folder a stored path stands for (nil or blank = the default).
    static func rootURL(forStoredPath stored: String?) -> URL {
        let trimmed = stored?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? defaultRootURL : URL(fileURLWithPath: trimmed, isDirectory: true)
    }
}

/// Standalone, AI-free repo cloning for the catalog. Clones a repo into the
/// clone folder, one subfolder per category, and helps open it — no intelligence
/// pipeline, no analysis, no git-lfs requirement (LFS filters are bypassed in
/// GitClient so LFS repos still clone).
enum CatalogCloneService {

    enum CloneError: LocalizedError {
        case invalidURL
        case folderInUse(String)
        case alreadyCloning
        case notCloned(String)

        var errorDescription: String? {
            switch self {
            case .invalidURL:
                return "This repo doesn't have a valid GitHub URL to clone."
            case let .folderInUse(path):
                return "A non-git folder already exists at \(path)."
            case .alreadyCloning:
                return "This repo is already being cloned."
            case let .notCloned(root):
                return "There's no clone of this repo in \(root), so nothing was moved to the Trash."
            }
        }
    }

    /// `owner/repo` (lowercased) of clones running right now. Main actor only.
    @MainActor private static var clonesInProgress: Set<String> = []

    // MARK: - Clone index (cached)

    /// Cached map of `owner/repo` (lowercased) → clone folder. Built by one scan of
    /// the clone tree; lookups are O(1). `isCloned`/`existingClone` are called per
    /// row on every list re-render, so scanning the filesystem each time made
    /// clicking sluggish — this cache fixes that. A clone or a remove updates
    /// its one entry (`noteClone`); a migration or a folder change invalidates.
    private static var cloneIndexCache: [String: URL]?
    private static let cloneIndexLock = NSLock()
    /// Bumped by every invalidation, so a background scan that started before
    /// one does not store its older result.
    private static var cloneIndexGeneration = 0

    /// Rescans the clone folder off the main thread (it can be a slow network
    /// drive), then swaps the result in. Badges keep using the old index until
    /// the swap. Returns whether the index may have changed (false only when
    /// the scan found exactly what was cached), so a return to the app
    /// redraws only when something on disk did (review C, M2 F1).
    @discardableResult
    static func refreshCloneIndex() async -> Bool {
        let root = CloneLocation.rootURL
        let generation = currentCloneIndexGeneration()
        let index = await Task.detached(priority: .utility) { scanCloneIndex(root: root) }.value
        return storeCloneIndex(index, ifGeneration: generation)
    }

    // Plain functions, because a lock cannot be held across an await.
    private static func currentCloneIndexGeneration() -> Int {
        cloneIndexLock.lock()
        defer { cloneIndexLock.unlock() }
        return cloneIndexGeneration
    }

    private static func storeCloneIndex(_ index: [String: URL], ifGeneration generation: Int) -> Bool {
        cloneIndexLock.lock()
        defer { cloneIndexLock.unlock() }
        guard cloneIndexGeneration == generation else { return true }
        let changed = cloneIndexCache != index
        cloneIndexCache = index
        return changed
    }

    /// Drop the cached clone index so the next lookup rescans (after a new clone,
    /// a migration, or any change to what's on disk).
    static func invalidateCloneIndex() {
        cloneIndexLock.lock()
        cloneIndexCache = nil
        cloneIndexGeneration += 1
        cloneIndexLock.unlock()
    }

    /// Records one clone made (`dir`) or removed (nil) in the cached index,
    /// so the next lookup does not scan the whole clone folder on the main
    /// thread (review C, M1 F7 D-P2: about 200 ms at 2,000 clones, after every
    /// clone and remove). With no index yet, the next lookup scans as before.
    /// Bumps the generation, so a background scan that began before this
    /// change does not store a result without it.
    static func noteClone(_ slug: String, at dir: URL?) {
        cloneIndexLock.lock()
        defer { cloneIndexLock.unlock() }
        cloneIndexGeneration += 1
        if cloneIndexCache != nil { cloneIndexCache?[slug] = dir }
    }

    /// Full scans a lookup had to run on the asking thread (tests count them).
    private(set) static var syncScans = 0

    private static func cloneIndex() -> [String: URL] {
        cloneIndexLock.lock()
        defer { cloneIndexLock.unlock() }
        if let cached = cloneIndexCache { return cached }
        syncScans += 1
        let index = scanCloneIndex(root: CloneLocation.rootURL)
        cloneIndexCache = index
        return index
    }

    /// File inside `.git` that says reshelf made this clone. A checkout without
    /// it is not ours, even at `<root>/<folder>/<repo>` inside a custom clone
    /// folder — Remove Local Clone would trash it and Pull would reset it.
    static let cloneMarkerFileName = "reshelf-clone"

    static func cloneMarkerURL(for dir: URL) -> URL {
        dir.appendingPathComponent(".git", isDirectory: true)
            .appendingPathComponent(cloneMarkerFileName)
    }

    static func hasCloneMarker(_ dir: URL) -> Bool {
        FileManager.default.fileExists(atPath: cloneMarkerURL(for: dir).path)
    }

    /// Writes the marker. No-op when `.git` is missing or is a file (a worktree
    /// or submodule), so we never create a fake `.git` directory.
    static func writeCloneMarker(at dir: URL) {
        let gitDir = dir.appendingPathComponent(".git")
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: gitDir.path, isDirectory: &isDirectory),
              isDirectory.boolValue else { return }
        let url = cloneMarkerURL(for: dir)
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try? "reshelf\n".write(to: url, atomically: true, encoding: .utf8)
    }

    /// The default clone folder only ever held clones reshelf made, from before
    /// the marker existed. Stamp those once. A custom folder is never stamped.
    private static func stampsLegacyMarkers(in root: URL) -> Bool {
        guard !CloneLocation.isCustom else { return false }
        return CloneLocation.sameFolder(root, CloneLocation.defaultRootURL)
    }

    /// Marks finished layout clones in `root` that predate the marker.
    /// Only call this for the default clone folder.
    @discardableResult
    static func stampLegacyCloneMarkers(root: URL) -> Int {
        var stamped = 0
        let fm = FileManager.default
        guard let categoryDirs = try? fm.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { return 0 }
        for dir in categoryDirs where (try? dir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            guard let entries = try? fm.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for entry in entries {
                guard !hasCloneMarker(entry),
                      fm.fileExists(atPath: entry.appendingPathComponent(".git").path),
                      let slug = originSlug(fromConfigAt: entry),
                      isLayoutFolderName(entry.lastPathComponent, forSlug: slug),
                      isFinishedCheckout(entry) else { continue }
                writeCloneMarker(at: entry)
                if hasCloneMarker(entry) { stamped += 1 }
            }
        }
        return stamped
    }

    /// Set once the custom-folder adopt step below has run.
    static let legacyAdoptDoneKey = "reshelf.legacyCloneAdoptDone"

    /// One time, on the first launch of a build with the marker: a custom clone
    /// folder can hold clones an older build made, which have no marker and
    /// would lose their Cloned badge (and Clone would download a second copy).
    /// Only runs for the folder that was already set then; a folder chosen
    /// later was never written to by an older build.
    @discardableResult
    static func adoptLegacyClonesIfNeeded(_ projects: [ToolProject]) -> Int {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: legacyAdoptDoneKey) else { return 0 }
        guard CloneLocation.isCustom else {
            defaults.set(true, forKey: legacyAdoptDoneKey)
            return 0
        }
        let root = CloneLocation.rootURL
        // A network drive that isn't mounted yet: try again next launch.
        guard FileManager.default.fileExists(atPath: root.path) else { return 0 }
        defaults.set(true, forKey: legacyAdoptDoneKey)
        let adopted = adoptLegacyClones(projects, root: root)
        if adopted > 0 { invalidateCloneIndex() }
        return adopted
    }

    /// Marks an unmarked checkout only at the exact folder reshelf would have
    /// cloned a catalog row into (`<root>/<its category>/<repo>` or
    /// `<owner>-<repo>`), finished, with that repo as its origin. Anything
    /// else in a custom folder may be the user's own project and stays unmarked.
    @discardableResult
    static func adoptLegacyClones(_ projects: [ToolProject], root: URL) -> Int {
        var adopted = 0
        let fm = FileManager.default
        for project in projects {
            guard let (owner, repo) = GitHubRepositoryURL.ownerAndRepo(from: project.githubURL) else { continue }
            let dir = root.appendingPathComponent(categoryFolderName(for: project), isDirectory: true)
            for name in [repo, "\(owner)-\(repo)"] {
                let path = dir.appendingPathComponent(name, isDirectory: true)
                var isDirectory: ObjCBool = false
                guard !hasCloneMarker(path),
                      fm.fileExists(atPath: path.appendingPathComponent(".git").path, isDirectory: &isDirectory),
                      isDirectory.boolValue,
                      originMatches(path, owner: owner, repo: repo),
                      isFinishedCheckout(path) else { continue }
                writeCloneMarker(at: path)
                if hasCloneMarker(path) { adopted += 1 }
            }
        }
        return adopted
    }

    /// `owner/repo` → clone folder for every finished checkout reshelf made
    /// (the marker), at `<root>/<Category>/<repo>` or `<owner>-<repo>`, named
    /// after its own origin. Anything else under the root is not ours.
    /// Half-written clones are skipped too (`isFinishedCheckout`).
    static func scanCloneIndex(root: URL) -> [String: URL] {
        // One pass: the default folder's unmarked layout clones are stamped
        // as they are read (review 21 Dec: a stamping pass, then a reading
        // pass, read every clone's .git/config twice).
        scanCloneIndex(root: root, stampingUnmarked: stampsLegacyMarkers(in: root))
    }

    /// Tests name the stamping themselves: it only ever runs in the real
    /// default folder, which a test must not touch.
    static func scanCloneIndex(root: URL, stampingUnmarked: Bool) -> [String: URL] {
        readCloneIndex(root: root, stampingUnmarked: stampingUnmarked)
    }

    /// Launch: the first scan starts off the main thread, so the window's
    /// first draw usually finds the index ready. The lock makes a draw that
    /// asks first wait for this scan, never run a second one.
    static func warmCloneIndex() {
        DispatchQueue.global(qos: .userInitiated).async {
            cloneIndexLock.lock()
            defer { cloneIndexLock.unlock() }
            guard cloneIndexCache == nil else { return }
            cloneIndexCache = scanCloneIndex(root: CloneLocation.rootURL)
        }
    }

    /// The clones in a folder the user just left, counted without writing
    /// anything: in the default folder a clone made before the marker counts
    /// too, as it did while that folder was in use (review C, F19).
    static func countClonesLeft(in root: URL) -> Int {
        readCloneIndex(root: root, unmarkedLayoutClones: CloneLocation.sameFolder(root, CloneLocation.defaultRootURL)).count
    }

    private static func readCloneIndex(root: URL, unmarkedLayoutClones: Bool = false,
                                       stampingUnmarked: Bool = false) -> [String: URL] {
        var index: [String: URL] = [:]
        let fm = FileManager.default
        guard let categoryDirs = try? fm.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { return index }
        for dir in categoryDirs where (try? dir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            guard let entries = try? fm.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for entry in entries {
                let marked = hasCloneMarker(entry)
                guard marked || unmarkedLayoutClones || stampingUnmarked,
                      fm.fileExists(atPath: entry.appendingPathComponent(".git").path),
                      let slug = originSlug(fromConfigAt: entry),
                      isLayoutFolderName(entry.lastPathComponent, forSlug: slug),
                      isFinishedCheckout(entry) else { continue }
                if !marked, stampingUnmarked {
                    writeCloneMarker(at: entry)
                    // A folder the marker could not be written to stays out, as before.
                    guard unmarkedLayoutClones || hasCloneMarker(entry) else { continue }
                }
                if index[slug] == nil { index[slug] = entry }
            }
        }
        return index
    }

    /// Whether `folderName` is a name reshelf gives a clone of `slug`
    /// (`owner/repo`, lowercased): `<repo>` or the `<owner>-<repo>` fallback.
    static func isLayoutFolderName(_ folderName: String, forSlug slug: String) -> Bool {
        let parts = slug.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return false }
        let name = folderName.lowercased()
        return name == parts[1] || name == "\(parts[0])-\(parts[1])"
    }

    /// A finished checkout: HEAD points at a commit and git wrote the index
    /// (the last step of a clone). A clone killed midway (app quit, crash,
    /// power cut) leaves `.git` with origin set but no HEAD branch, or no
    /// index if it died during checkout. File reads only — no git process —
    /// because the clone index runs this for every clone on the main thread.
    static func isFinishedCheckout(_ dir: URL) -> Bool {
        let gitDir = dir.appendingPathComponent(".git", isDirectory: true)
        let fm = FileManager.default
        guard fm.fileExists(atPath: gitDir.appendingPathComponent("index").path),
              let head = try? String(contentsOf: gitDir.appendingPathComponent("HEAD"), encoding: .utf8)
        else { return false }
        let target = head.trimmingCharacters(in: .whitespacesAndNewlines)
        guard target.hasPrefix("ref:") else {
            // Detached HEAD: a commit id.
            return target.count >= 40 && target.allSatisfy(\.isHexDigit)
        }
        // reftable repos keep refs in binary tables; the index file is the
        // evidence there.
        if fm.fileExists(atPath: gitDir.appendingPathComponent("reftable").path) { return true }
        let ref = target.dropFirst(4).trimmingCharacters(in: .whitespaces)
        guard ref.hasPrefix("refs/") else { return false }
        if let loose = try? String(contentsOf: gitDir.appendingPathComponent(ref), encoding: .utf8),
           !loose.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        guard let packed = try? String(contentsOf: gitDir.appendingPathComponent("packed-refs"), encoding: .utf8)
        else { return false }
        return packed.split(whereSeparator: \.isNewline).contains { $0.hasSuffix(" \(ref)") }
    }

    /// A clone whose download started and whose checkout never wrote the index.
    /// An unborn or orphan branch has no commit objects yet (or it has an
    /// index), so it is not this and must not be thrown away.
    static func isAbortedClone(_ dir: URL) -> Bool {
        let gitDir = dir.appendingPathComponent(".git", isDirectory: true)
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: gitDir.path, isDirectory: &isDirectory),
              isDirectory.boolValue,
              !fm.fileExists(atPath: gitDir.appendingPathComponent("index").path) else { return false }
        let objects = gitDir.appendingPathComponent("objects")
        if let packs = try? fm.contentsOfDirectory(atPath: objects.appendingPathComponent("pack").path),
           packs.contains(where: { $0.hasSuffix(".pack") }) {
            return true
        }
        guard let top = try? fm.contentsOfDirectory(atPath: objects.path) else { return false }
        return top.contains { name in
            name.count == 2 && name.allSatisfy(\.isHexDigit)
        }
    }

    /// Hidden file beside a clone reshelf has started (`<Category>/.<repo>.reshelf-cloning`),
    /// removed when git returns. A clone killed before any objects arrived
    /// looks exactly like a fresh `git init` with origin set; this file is how
    /// reshelf knows that folder is its own leftover. The scans skip hidden files.
    static func cloneInProgressURL(for dest: URL) -> URL {
        dest.deletingLastPathComponent()
            .appendingPathComponent(".\(dest.lastPathComponent).reshelf-cloning")
    }

    /// A folder at `dest` that reshelf may replace: a clone that never wrote
    /// its index, or one reshelf started and never finished.
    static func isLeftoverClone(_ dest: URL) -> Bool {
        guard !isFinishedCheckout(dest) else { return false }
        return isAbortedClone(dest) || FileManager.default.fileExists(atPath: cloneInProgressURL(for: dest).path)
    }

    /// Extract `owner/repo` (lowercased) from a checkout's `.git/config` origin URL,
    /// handling https and ssh forms (`github.com/owner/repo[.git]`, `github.com:owner/repo`).
    static func originSlug(fromConfigAt dir: URL) -> String? {
        guard let config = try? String(contentsOf: dir.appendingPathComponent(".git/config"), encoding: .utf8)
        else { return nil }
        return originSlug(fromConfig: config)
    }

    /// The origin remote's GitHub slug. The first `github.com` in the file can
    /// be another remote, or a comment, and must not decide the identity.
    static func originSlug(fromConfig config: String) -> String? {
        var inOrigin = false
        for raw in config.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                inOrigin = line.lowercased() == "[remote \"origin\"]"
                continue
            }
            guard inOrigin else { continue }
            guard line.lowercased().hasPrefix("url") else { continue }
            guard let equals = line.firstIndex(of: "=") else { continue }
            let url = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            guard let hostRange = url.range(of: "github.com", options: .caseInsensitive) else { return nil }
            var rest = url[hostRange.upperBound...]
            guard let sep = rest.first, sep == ":" || sep == "/" else { return nil }
            rest = rest.dropFirst()
            let path = rest.prefix { !$0.isWhitespace }
            guard let (owner, repo) = GitHubRepositoryURL.ownerAndRepo(from: "github.com/\(path)") else { return nil }
            return "\(owner)/\(repo)".lowercased()
        }
        return nil
    }

    /// Sanitized, human-readable folder name for a project's category, so clones
    /// are grouped by category (`<repos>/<Category>/<repo>`) — e.g. point an AI
    /// agent at just the "Note Taking" folder. "AI / Agent" → "AI Agent"; blank
    /// → "Uncategorized".
    static func categoryFolderName(for project: ToolProject) -> String {
        folderName(forCategory: project.category)
    }

    static func folderName(forCategory category: String) -> String {
        let cleaned = category
            .replacingOccurrences(of: "/", with: " ")
            .replacingOccurrences(of: ":", with: " ")
            .replacingOccurrences(of: "\\", with: " ")
            .split(whereSeparator: { $0 == " " || $0 == "\t" || $0.isNewline })
            .joined(separator: " ")
        // "." or ".." would put clones in the root or above it.
        return cleaned.isEmpty || cleaned == "." || cleaned == ".." ? "Uncategorized" : cleaned
    }

    /// Where a NEW clone should go: under the project's category subfolder, the
    /// flat repo name first (clean), then `<owner>-<repo>` as a collision fallback.
    private static func candidatePaths(owner: String, repo: String, category: String) -> [URL] {
        let dir = CloneLocation.rootURL.appendingPathComponent(category, isDirectory: true)
        return [
            dir.appendingPathComponent(repo, isDirectory: true),
            dir.appendingPathComponent("\(owner)-\(repo)", isDirectory: true),
        ]
    }

    /// Whether the git clone at `dir` is actually this owner/repo (so a same-named
    /// folder for a *different* repo doesn't get mistaken for it).
    private static func originMatches(_ dir: URL, owner: String, repo: String) -> Bool {
        // Exact slug comparison, not substring: `contains("kika/tool")` also
        // matched a clone of "akika/tool", silently adopting a different repo's
        // checkout as this one's clone.
        originSlug(fromConfigAt: dir) == "\(owner)/\(repo)".lowercased()
    }

    /// The existing clone for a project, if one is present. O(1) lookup in the
    /// cached clone index — finds the clone regardless of which category folder it
    /// sits in (even after the repo is recategorized), and stays fast when called
    /// per row during list rendering.
    static func existingClone(for project: ToolProject) -> URL? {
        existingClone(githubURL: project.githubURL)
    }

    static func existingClone(githubURL: String) -> URL? {
        guard let (owner, repo) = GitHubRepositoryURL.ownerAndRepo(from: githubURL) else { return nil }
        let slug = "\(owner)/\(repo)".lowercased()
        guard let cached = cloneIndex()[slug] else { return nil }
        // Self-heal: if the user deleted the folder in Finder, the cached entry is
        // stale: drop it so the Cloned badge clears without an app restart, and
        // rescan off the main thread in case a copy sits elsewhere (review C:
        // this rescanned the whole folder in the middle of drawing a row).
        guard FileManager.default.fileExists(atPath: cached.appendingPathComponent(".git").path) else {
            noteClone(slug, at: nil)
            // Redraw only when the rescan found something new (a copy in
            // another folder): the rows asked before it finished (second
            // look 6).
            Task { if await refreshCloneIndex() { AppRefreshBus.emit(.catalogStateUpdated) } }
            return nil
        }
        return cached
    }

    /// Where a project is/would be cloned: the existing clone, else the first free
    /// candidate under its category subfolder (`<category>/<repo>`, then
    /// `<category>/<owner>-<repo>`).
    static func destination(for project: ToolProject) -> URL? {
        destination(githubURL: project.githubURL, category: project.category)
    }

    static func destination(githubURL: String, category: String) -> URL? {
        if let existing = existingClone(githubURL: githubURL) { return existing }
        guard let (owner, repo) = GitHubRepositoryURL.ownerAndRepo(from: githubURL) else { return nil }
        let candidates = candidatePaths(owner: owner, repo: repo, category: folderName(forCategory: category))
        let fm = FileManager.default
        for path in candidates {
            if originMatches(path, owner: owner, repo: repo) {
                // Ours (marked), or a clone of ours that died midway (no
                // finished checkout yet, so the marker was never written).
                // A finished checkout without the marker is someone else's.
                if hasCloneMarker(path) || !isFinishedCheckout(path) { return path }
                continue
            }
            if !fm.fileExists(atPath: path.path) { return path }
        }
        return candidates.last
    }

    /// One-time tidy: move legacy flat clones (sitting directly in the clone root)
    /// into their project's category subfolder. No-op once everything is organized.
    @discardableResult
    static func migrateClonesIntoCategoryFolders(_ projects: [ToolProject]) -> Int {
        // Flat clones only ever existed in the default folder. A custom clone
        // folder may be a dev folder, whose own checkouts must never be moved.
        guard !CloneLocation.isCustom else { return 0 }
        return migrateFlatClones(projects, root: CloneLocation.rootURL)
    }

    /// The move itself, for a given clone folder (tests use a temp one).
    static func migrateFlatClones(_ projects: [ToolProject], root: URL) -> Int {
        let fm = FileManager.default
        // One read of the clone folder, then only names that are there are
        // checked (review C, F4: two file checks per repo at every launch).
        guard let topLevel = try? fm.contentsOfDirectory(atPath: root.path) else { return 0 }
        // Lower-cased: the file check it replaced ignored case, as APFS does
        // (second look 4).
        let present = Set(topLevel.map { $0.lowercased() })
        var moved = 0
        for project in projects {
            guard let (owner, repo) = GitHubRepositoryURL.ownerAndRepo(from: project.githubURL) else { continue }
            for name in [repo, "\(owner)-\(repo)"] where present.contains(name.lowercased()) {
                let flat = root.appendingPathComponent(name, isDirectory: true)
                guard fm.fileExists(atPath: flat.appendingPathComponent(".git").path),
                      originMatches(flat, owner: owner, repo: repo) else { continue }
                let categoryDir = root.appendingPathComponent(categoryFolderName(for: project), isDirectory: true)
                let dest = categoryDir.appendingPathComponent(name, isDirectory: true)
                guard flat.path != dest.path, !fm.fileExists(atPath: dest.path) else { continue }
                do {
                    try fm.createDirectory(at: categoryDir, withIntermediateDirectories: true)
                    try fm.moveItem(at: flat, to: dest)
                    moved += 1
                } catch { /* leave in place on failure */ }
                break
            }
        }
        if moved > 0 { invalidateCloneIndex() }
        return moved
    }

    /// One-time move for merged categories: every clone in an old category
    /// folder goes into the merged one (`<root>/Coding Agents/x` →
    /// `<root>/AI Agent/x`). A name already taken in the target stays where it
    /// is — clone lookup scans every category folder, so it is still found. An
    /// old folder left with nothing but .DS_Store is tidied away.
    /// A custom clone folder is left completely alone: it may be a dev folder,
    /// and this move does not check that an entry is a clone.
    @discardableResult
    static func mergeCategoryFolders(_ merges: [String: String]) -> Int {
        guard !CloneLocation.isCustom else { return 0 }
        let fm = FileManager.default
        let root = CloneLocation.rootURL
        var moved = 0
        for (oldCategory, newCategory) in merges {
            let oldDir = root.appendingPathComponent(folderName(forCategory: oldCategory), isDirectory: true)
            let newDir = root.appendingPathComponent(folderName(forCategory: newCategory), isDirectory: true)
            guard oldDir.path != newDir.path,
                  let entries = try? fm.contentsOfDirectory(atPath: oldDir.path) else { continue }
            for entry in entries where entry != ".DS_Store" {
                let dest = newDir.appendingPathComponent(entry, isDirectory: true)
                guard !fm.fileExists(atPath: dest.path) else { continue }
                do {
                    try fm.createDirectory(at: newDir, withIntermediateDirectories: true)
                    try fm.moveItem(at: oldDir.appendingPathComponent(entry, isDirectory: true), to: dest)
                    moved += 1
                } catch { /* leave in place on failure */ }
            }
            if let leftovers = try? fm.contentsOfDirectory(atPath: oldDir.path),
               leftovers.allSatisfy({ $0 == ".DS_Store" }) {
                try? fm.removeItem(at: oldDir)
            }
        }
        if moved > 0 { invalidateCloneIndex() }
        return moved
    }

    static func isCloned(_ project: ToolProject) -> Bool {
        existingClone(for: project) != nil
    }

    /// Clones the project (full clone). Returns the local path; returns the existing
    /// path if already cloned. Clears an empty/failed leftover at the target first.
    ///
    /// @MainActor (like `updateStatus`/`pull` below): these take a SwiftData
    /// @Model bound to the main context, and a nonisolated async func hops to
    /// the cooperative pool (SE-0338), racing its model reads against
    /// main-actor writes. Git itself still runs off-main inside GitClient.
    @MainActor
    static func clone(_ project: ToolProject) async throws -> URL {
        // The row can be deleted during the rescan or while git runs, and
        // reading a deleted model can be a fatal SwiftData error: only these
        // copies are read from here on (review 21 Dec). The clone still lands.
        let githubURL = project.githubURL
        let category = project.category
        let projectID = project.id
        if let existing = existingClone(githubURL: githubURL) { return existing }
        // The index only self-heals stale HITS (folder deleted behind its back),
        // not stale MISSES (clone appeared behind its back). Before concluding a
        // network clone is needed, rescan once — otherwise a repo that's already
        // on disk shows un-cloned, and cloning it again errors or duplicates.
        // Off the main thread; the badges keep the old index meanwhile.
        await refreshCloneIndex()
        if let existing = existingClone(githubURL: githubURL) { return existing }
        guard let (owner, repo) = GitHubRepositoryURL.ownerAndRepo(from: githubURL),
              let dest = destination(githubURL: githubURL, category: category) else {
            throw CloneError.invalidURL
        }
        let fm = FileManager.default
        // The list and the inspector each have a Clone button: a second clone of
        // the same repo while the first runs would see the first one's
        // half-written folder below and trash it.
        let slug = "\(owner)/\(repo)".lowercased()
        guard !clonesInProgress.contains(slug) else { throw CloneError.alreadyCloning }
        clonesInProgress.insert(slug)
        defer { clonesInProgress.remove(slug) }

        if fm.fileExists(atPath: dest.path) {
            if originMatches(dest, owner: owner, repo: repo) {
                // Adopt only a clone reshelf made. A finished checkout without
                // the marker is the user's own project: leave it untouched.
                if hasCloneMarker(dest),
                   isFinishedCheckout(dest),
                   await GitClient().headResolves(repositoryURL: dest) {
                    noteClone(slug, at: dest)
                    AppRefreshBus.emit(.catalogStateUpdated)
                    return dest
                }
                // Trash only a clone that never wrote its index (killed midway),
                // or one reshelf started and never finished. An unborn branch
                // someone made has neither: leave it and report the folder in use.
                if isLeftoverClone(dest) {
                    try trash(dest)
                }
            }
        }

        if fm.fileExists(atPath: dest.path) {
            // A plain file, or a folder we cannot read, is not an empty
            // leftover. contentsOfDirectory fails on a file, and treating that
            // as "empty" used to delete the file for good.
            var isDirectory: ObjCBool = false
            let exists = fm.fileExists(atPath: dest.path, isDirectory: &isDirectory)
            let contents = exists && isDirectory.boolValue
                ? (try? fm.contentsOfDirectory(atPath: dest.path)) : nil
            if let contents, contents.isEmpty || contents.allSatisfy({ $0 == ".DS_Store" }) {
                try trash(dest)
            } else {
                throw CloneError.folderInUse(dest.path)
            }
        }

        try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        let url = remoteURL(owner, repo)
        let inProgress = cloneInProgressURL(for: dest)
        try? Data().write(to: inProgress)
        do {
            try await GitClient().clone(repositoryURL: url, destinationURL: dest)
        } catch {
            // git removes its folder on a normal failure. If one is left, the
            // file stays so the next Clone can replace it.
            if !fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: inProgress) }
            throw error
        }
        writeCloneMarker(at: dest)
        try? fm.removeItem(at: inProgress)
        noteClone(slug, at: dest)
        // The first clone made the clones folder: the watcher can start now.
        CloneFolderWatcher.shared.startIfWaiting()
        forgetUpdateStatus(for: projectID)
        // Clones live on disk, not in SwiftData, so no @Query sees this one:
        // the sidebar's Cloned count and the row badges wait for this event.
        AppRefreshBus.emit(.catalogStateUpdated)
        return dest
    }

    /// Where a clone comes from. Tests point it at a local repo.
    nonisolated(unsafe) static var remoteURL: (String, String) -> String = { "https://github.com/\($0)/\($1)" }

    /// Moves a folder to the Trash. Tests point it at a temporary folder so
    /// nothing of theirs lands in the user's Trash.
    nonisolated(unsafe) static var trash: (URL) throws -> Void = {
        try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
    }

    /// Remove a project's local clone. The folder is moved to the Trash (not
    /// deleted outright) so the user can recover it; an emptied category folder is
    /// tidied away too. The catalog entry itself is untouched.
    @MainActor
    static func removeClone(_ project: ToolProject) throws {
        // Throws rather than returning quietly: callers say "Moved to the Trash"
        // on success, and a clone in an earlier clone folder isn't found here.
        guard let dir = existingClone(for: project) else {
            throw CloneError.notCloned(CloneLocation.rootURL.path)
        }
        let fm = FileManager.default
        try trash(dir)
        let parent = dir.deletingLastPathComponent()
        if parent.path != CloneLocation.rootURL.path,
           let leftovers = try? fm.contentsOfDirectory(atPath: parent.path),
           leftovers.allSatisfy({ $0 == ".DS_Store" }) {
            try? fm.removeItem(at: parent)
        }
        // A second copy of the repo elsewhere shows again on the watcher's
        // next scan (it sees the move to the Trash).
        if let (owner, repo) = GitHubRepositoryURL.ownerAndRepo(from: project.githubURL) {
            noteClone("\(owner)/\(repo)".lowercased(), at: nil)
        } else {
            invalidateCloneIndex()
        }
        forgetUpdateStatus(for: project.id)
        AppRefreshBus.emit(.catalogStateUpdated)
    }

    // MARK: - Updates (plain git — no AI)

    enum UpdateStatus: Equatable {
        case upToDate
        case updatesAvailable
        case error(String)
    }

    /// Compares the local clone's commit to its upstream tip (the checked-out
    /// branch on the remote, else the default branch) via a cheap `ls-remote`
    /// (no fetch). Different SHA → upstream has updates.
    /// Every answer is kept for the session (`knownUpdateStatus`).
    @MainActor
    static func updateStatus(for project: ToolProject) async -> UpdateStatus {
        let id = project.id
        let status = await freshUpdateStatus(for: project)
        rememberUpdateStatus(status, for: id)
        return status
    }

    @MainActor
    private static func freshUpdateStatus(for project: ToolProject) async -> UpdateStatus {
        let id = project.id
        guard let dir = existingClone(for: project) else { return .error("Not cloned.") }
        let git = GitClient()
        do {
            async let localTask = git.currentHead(repositoryURL: dir)
            async let remoteTask = git.remoteTipForCheckout(repositoryURL: dir)
            let (local, remote) = try await (localTask, remoteTask)
            guard let local, let remote else { return .error("Couldn't read commits.") }
            if local == remote { return .upToDate }
            // A clone with its own commits on top of upstream's tip is not behind.
            if await git.headContains(remote, repositoryURL: dir) { return .upToDate }
            // The two commits "what changed" lists between (UpstreamChanges).
            knownUpdateTips[id] = (local, remote)
            return .updatesAvailable
        } catch {
            return .error(error.localizedDescription)
        }
    }

    /// The clone's commit and upstream's tip, for each repo found behind this
    /// session; gone once it is up to date or forgotten.
    @MainActor private static var knownUpdateTips: [UUID: (local: String, remote: String)] = [:]

    @MainActor
    static func updateTips(for id: UUID) -> (local: String, remote: String)? {
        knownUpdateTips[id]
    }

    /// The last update check per project, for this session only (in memory).
    /// Selecting a cloned repo again reuses it instead of another `ls-remote`;
    /// Check, Check Clones for Updates and Pull replace it. Errors aren't
    /// kept, so the next selection asks again.
    @MainActor private static var knownUpdateStatus: [UUID: UpdateStatus] = [:]

    @MainActor
    static func cachedUpdateStatus(for id: UUID) -> UpdateStatus? {
        knownUpdateStatus[id]
    }

    @MainActor
    static func rememberUpdateStatus(_ status: UpdateStatus, for id: UUID) {
        if case .error = status { knownUpdateStatus[id] = nil } else { knownUpdateStatus[id] = status }
        if status != .updatesAvailable { knownUpdateTips[id] = nil }
    }

    @MainActor
    static func forgetUpdateStatus(for id: UUID) {
        knownUpdateStatus[id] = nil
        knownUpdateTips[id] = nil
    }

    /// Sync the clone to its upstream: the checked-out branch when upstream has
    /// it, else the default branch (LFS-bypassed, like clone).
    /// Fast-forwards when possible; resets to upstream when the clone has diverged
    /// (e.g. the project force-pushed/rebased its default branch) so updates don't
    /// get stuck. Throws `GitClientError.localChangesPresent` — leaving the clone
    /// untouched — if the working tree has local edits or the clone has commits
    /// of its own that upstream never had. After a successful pull
    /// the repo's GitHub info (stars, license, last activity) is refreshed too:
    /// cloned repos are skipped by Refresh Repo Info, so this is their refresh.
    @MainActor
    static func pull(_ project: ToolProject) async throws {
        guard let dir = existingClone(for: project) else { throw CloneError.invalidURL }
        // The row can be deleted during the git work: keep only plain values.
        let projectID = project.id
        let context = project.modelContext
        try await GitClient().syncToUpstream(repositoryURL: dir)
        rememberUpdateStatus(.upToDate, for: projectID)
        if let context, let live = LiveProject.fetch(projectID, in: context) {
            _ = await RepoInfoRefreshService.refresh([live], context: context)
        }
    }

    // MARK: - Opening

    @MainActor
    static func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @MainActor
    static func openInTerminal(_ url: URL) {
        let terminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        NSWorkspace.shared.open([url], withApplicationAt: terminal,
                                configuration: NSWorkspace.OpenConfiguration())
    }

    /// Code editors found in /Applications, for an "Open in…" menu.
    static func installedEditors() -> [(name: String, appURL: URL)] {
        let candidates: [(String, String)] = [
            ("Visual Studio Code", "/Applications/Visual Studio Code.app"),
            ("Cursor", "/Applications/Cursor.app"),
            ("Zed", "/Applications/Zed.app"),
            ("Sublime Text", "/Applications/Sublime Text.app"),
            ("Nova", "/Applications/Nova.app"),
            ("Xcode", "/Applications/Xcode.app"),
        ]
        return candidates
            .filter { FileManager.default.fileExists(atPath: $0.1) }
            .map { (name: $0.0, appURL: URL(fileURLWithPath: $0.1)) }
    }

    @MainActor
    static func open(_ url: URL, inEditorAt appURL: URL) {
        NSWorkspace.shared.open([url], withApplicationAt: appURL,
                                configuration: NSWorkspace.OpenConfiguration())
    }
}

/// Live clones folder (Kika, 10 Nov; the idea from SkillDeck, MIT, which
/// watches its skill folders; no code taken from it). Watches the clone root
/// with FSEvents so a clone an agent's shelf.py made, or a folder trashed in
/// Finder, shows in reshelf without switching windows. Cheap: FSEvents
/// coalesces for a second, only changes at the category level or a clone's
/// `.git` (where the reshelf marker lands) count, one rescan per burst, no
/// polling. The app stops it while hidden.
final class CloneFolderWatcher {
    static let shared = CloneFolderWatcher()

    private var stream: FSEventStreamRef?
    private(set) var root: URL?
    private var onChange: (() -> Void)?
    private var pending: DispatchWorkItem?
    private let queue = DispatchQueue(label: "reshelf.clone-folder-watcher")
    /// Quiet time after the last relevant event before one rescan.
    var settle: TimeInterval = 1.0

    var isRunning: Bool { stream != nil }
    /// The folder did not exist yet when asked to watch it (fresh install, an
    /// unplugged drive): `startIfWaiting` starts once it does (build 41 review).
    private var waiting: (root: URL, onChange: () -> Void)?
    var isWaiting: Bool { waiting != nil }

    /// Starts (or restarts, when the folder changed) watching `root`.
    /// `onChange` runs on the main queue.
    func start(root: URL, onChange: @escaping () -> Void) {
        // Real path: FSEvents reports /private/var for /var, and a custom
        // clone folder can be a link.
        let standardized = root.resolvingSymlinksInPath().standardizedFileURL
        self.onChange = onChange
        if stream != nil, self.root == standardized { return }
        stop()
        guard FileManager.default.fileExists(atPath: standardized.path) else {
            waiting = (standardized, onChange)
            return
        }
        self.root = standardized
        // The callback reads these on the watcher's queue (no race with main).
        queue.sync {
            queueRoot = standardized.path
            seenMarked = []
        }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<CloneFolderWatcher>.fromOpaque(info).takeUnretainedValue()
            let list = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            watcher.received(Array(list.prefix(count)))
        }
        guard let created = FSEventStreamCreate(
            kCFAllocatorDefault, callback, &context, [standardized.path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1.0,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes)) else { return }
        FSEventStreamSetDispatchQueue(created, queue)
        FSEventStreamStart(created)
        stream = created
    }

    /// After a clone, or when the app comes to the front: the folder may exist now.
    func startIfWaiting() {
        guard stream == nil, let waiting, FileManager.default.fileExists(atPath: waiting.root.path) else { return }
        start(root: waiting.root, onChange: waiting.onChange)
    }

    func stop() {
        waiting = nil
        pending?.cancel()
        pending = nil
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    /// Watcher-queue copies: the root being watched, and the `.git` folders
    /// already seen with reshelf's marker.
    private var queueRoot: String?
    private var seenMarked: Set<String> = []

    private func received(_ paths: [String]) {
        guard let root = queueRoot else { return }
        // Every path, no early exit: a marker seen in this batch is recorded.
        var relevant = false
        for path in paths where Self.isRelevant(path, root: root) {
            if countsGitWrite(at: path, root: root) { relevant = true }
        }
        guard relevant else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.pending?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.onChange?() }
            self.pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + self.settle, execute: work)
        }
    }

    /// A change in a clone's `.git` matters only until its marker is there
    /// and seen once: after that, `git status`, a fetch or an editor's git
    /// writing there would rescan the whole root each time (d135). Paths of
    /// other shapes always count. Runs on the watcher's queue.
    private func countsGitWrite(at path: String, root: String) -> Bool {
        let gitDir = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL
        guard gitDir.lastPathComponent == ".git", gitDir.path != root else { return true }
        return Self.countsGitWrite(gitDir: gitDir, seen: &seenMarked)
    }

    /// True while the clone has no marker (a clone in progress, or one a
    /// scan may stamp), and once more when the marker first shows up.
    static func countsGitWrite(gitDir: URL, seen: inout Set<String>) -> Bool {
        let marked = FileManager.default.fileExists(
            atPath: gitDir.appendingPathComponent(CatalogCloneService.cloneMarkerFileName).path)
        guard marked else { return true }
        return seen.insert(gitDir.path).inserted
    }

    /// The root, a category folder (a clone folder appeared or went), or a
    /// clone's `.git` (its marker was written). Not the files inside a clone.
    static func isRelevant(_ path: String, root: String) -> Bool {
        let rootParts = URL(fileURLWithPath: root).resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let parts = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.pathComponents
        guard parts.count >= rootParts.count, Array(parts.prefix(rootParts.count)) == rootParts else { return false }
        let rel = Array(parts.dropFirst(rootParts.count))
        if rel.count <= 1 { return true }
        return rel.count == 3 && rel[2] == ".git"
    }
}

extension CatalogCloneService {
    /// True when the clone has tracked edits (the same check Pull makes before
    /// it refuses with `.localChangesPresent`); nil when it is not cloned or
    /// git could not tell. One local `git status`, no network.
    @MainActor
    static func hasLocalEdits(for project: ToolProject) async -> Bool? {
        guard let dir = existingClone(for: project) else { return nil }
        guard let clean = try? await GitClient().workingTreeIsClean(repositoryURL: dir) else { return nil }
        return !clean
    }
}

/// Clones with local edits (Kika, 10 Nov; the idea from cortex, MIT, whose
/// Repos page shows uncommitted files; no code taken from it). Filled only
/// when asked: selecting a cloned repo, Check Clones for Updates, and Pull.
/// Never a scan of every clone on its own. Session only.
@MainActor
final class CloneEditsStore: ObservableObject {
    static let shared = CloneEditsStore()
    @Published private(set) var edited: Set<UUID> = []

    /// Check Clones for Updates looks for local edits only in clones that are
    /// behind: those are the ones Pull would touch.
    static func checksEdits(after status: CatalogCloneService.UpdateStatus) -> Bool {
        if case .updatesAvailable = status { return true }
        return false
    }

    func set(_ id: UUID, hasEdits: Bool) {
        if hasEdits { edited.insert(id) } else { edited.remove(id) }
    }

    /// Checks one clone and remembers the answer; an unknown answer leaves
    /// the last one.
    @discardableResult
    func check(_ project: ToolProject) async -> Bool? {
        // Callers often hold a row across an earlier await; a deleted model
        // traps on its first read (crash 5866, Check Clones for Updates).
        guard LiveProject.isAlive(project) else { return nil }
        let id = project.id
        guard let edits = await CatalogCloneService.hasLocalEdits(for: project) else { return nil }
        set(id, hasEdits: edits)
        return edits
    }
}
