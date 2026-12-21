import Foundation
import SwiftData

/// Durable safety net for the catalog. Writes timestamped JSON snapshots to
/// `~/reshelf/backups/` on every meaningful change, keeps the most recent N, and
/// — critically — can auto-restore if the catalog ever comes up unexpectedly empty
/// (the exact failure that previously wiped data and silently re-seeded).
///
/// Snapshots use the same schema as manual JSON export, so any backup is a valid
/// export and any export is a valid restore source.
enum CatalogBackupService {
    /// How many routine snapshots to retain. Old ones are pruned oldest-first.
    /// Labelled backups (a reason like "Before removing …") are kept besides these.
    static let maxSnapshots = 30

    /// How many labelled "Before …" backups to keep, newest first. Each one is
    /// a full copy of the catalog, and every delete or batch move writes one.
    static let maxLabelledSnapshots = 40

    /// A labelled backup's file name ends in this (before `.json`), so pruning
    /// tells the two kinds apart without opening every file.
    static let labelledSuffix = "-before"

    /// Tests point backups at a temp folder; the app never sets this.
    static var backupsDirectoryOverride: URL?

    /// Kika's repos and their fits for the next snapshot. The app points this
    /// at `ProjectFitsService` at launch; tests leave it empty. Called on the
    /// main thread; given the store's context when one is at hand, so a
    /// routine snapshot also picks up shelf moves of fitted repos, and the
    /// rows it already fetched so they are not fetched twice.
    @MainActor static var myReposSource: (ModelContext?, [ToolProject]?) -> [MyRepoDTO] = { _, _ in [] }
    /// Puts a file's repos and fits back (only repos this Mac does not have).
    /// The app points this at `ProjectFitsService.merge`; tests leave it empty.
    @MainActor static var myReposRestorer: ([MyRepoDTO], ModelContext) -> (repos: Int, fits: Int) = { _, _ in (0, 0) }

    static var backupsDirectory: URL {
        if let override = backupsDirectoryOverride {
            try? FileManager.default.createDirectory(at: override, withIntermediateDirectories: true)
            return override
        }
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("reshelf", isDirectory: true)
            .appendingPathComponent("backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    // MARK: - Writing

    /// Writes a snapshot of the given projects, then prunes old ones. No-ops when
    /// the catalog is empty (never overwrite history with nothing) or when the
    /// newest snapshot is byte-identical (avoid churn on no-op saves).
    /// Folders ride along so a restore doesn't silently ungroup the catalog.
    /// `reason` labels a safety backup taken before a big change; a labelled
    /// one is always written, even when nothing changed since the newest file,
    /// so Restore from Backup can show "Before …" for every such action.
    /// Synchronous: the file is on disk when this returns, so a safety backup
    /// is in place before the change it protects.
    /// `false` when the file could not be written (full disk, a folder that
    /// is not a folder). Callers that are about to delete or move repos stop.
    /// An empty catalog and a routine snapshot that matches the newest file
    /// both count as success: there is nothing new to protect.
    @discardableResult
    static func writeSnapshot(_ projects: [ToolProject], folders: [CatalogFolder] = [], reason: String? = nil) -> Bool {
        let myRepos = Thread.isMainThread ? MainActor.assumeIsolated { myReposSource(nil, nil) } : []
        // An empty shelf is not backed up (it would hide the last real one),
        // except a labelled backup that carries My Repos: Remove from Sidebar
        // on an empty shelf then has its undo too (review C, F20).
        guard !projects.isEmpty || (reason != nil && !myRepos.isEmpty) else { return true }
        // Copied on the caller's thread: models must not cross threads.
        let rows = projects.map(CatalogProjectDTO.init)
        let folderRows = folders.map(CatalogFolderDTO.init)
        return writeQueue.sync { write(rows, folders: folderRows, myRepos: myRepos, reason: reason) }
    }

    /// A routine snapshot whose rows are copied here and written on the
    /// backup queue, so the caller does not wait for the encoding and the
    /// compare with the newest file (launch: 125 ms at 3,000 repos; review C,
    /// F4). Writes stay in order: the queue is serial.
    @MainActor
    static func writeSnapshotInBackground(_ projects: [ToolProject], folders: [CatalogFolder] = []) {
        guard !projects.isEmpty else { return }
        let rows = projects.map(CatalogProjectDTO.init)
        let folderRows = folders.map(CatalogFolderDTO.init)
        let myRepos = myReposSource(nil, nil)
        writeQueue.async { _ = write(rows, folders: folderRows, myRepos: myRepos, reason: nil) }
    }

    // MARK: - Routine snapshots (debounced)

    /// How long the catalog has to stay still before a routine snapshot is
    /// written. A bulk import changes the count once per repo; without the wait
    /// each change wrote a snapshot and 30 kept files were one import's worth.
    static var debounceDelay: TimeInterval = 2

    @MainActor private static var pendingSnapshot: Task<Void, Never>?

    /// Every write goes through here, one at a time. Routine snapshots encode
    /// and write here in the background; labelled and quit writes wait on it.
    private static let writeQueue = DispatchQueue(label: "reshelf.backup-writes", qos: .utility)

    /// Routine snapshot after a change: waits for `debounceDelay` without a
    /// newer call, then copies the catalog on main and writes it off main.
    @MainActor
    static func scheduleSnapshot(from context: ModelContext) {
        pendingSnapshot?.cancel()
        pendingSnapshot = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(debounceDelay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            pendingSnapshot = nil
            let projects = (try? context.fetch(FetchDescriptor<ToolProject>())) ?? []
            guard !projects.isEmpty else { return }
            let folders = (try? context.fetch(FetchDescriptor<CatalogFolder>(sortBy: [SortDescriptor(\.sortIndex)]))) ?? []
            let rows = projects.map(CatalogProjectDTO.init)
            let folderRows = folders.map(CatalogFolderDTO.init)
            let myRepos = myReposSource(context, projects)
            writeQueue.async { _ = write(rows, folders: folderRows, myRepos: myRepos, reason: nil) }
        }
    }

    /// On quit: drops the waiting routine snapshot and writes now, synchronously.
    @MainActor
    static func writeSnapshotNow(_ projects: [ToolProject], folders: [CatalogFolder] = []) {
        pendingSnapshot?.cancel()
        pendingSnapshot = nil
        writeSnapshot(projects, folders: folders)
    }

    /// Waits until every queued write is on disk (tests).
    static func waitForWrites() {
        writeQueue.sync {}
    }

    /// Runs on `writeQueue` only. `false` when the bytes could not be written.
    private static func write(_ rows: [CatalogProjectDTO], folders: [CatalogFolderDTO],
                              myRepos: [MyRepoDTO] = [], reason: String?) -> Bool {
        guard let data = try? encode(rows, folders: folders, myRepos: myRepos, reason: reason) else { return false }

        // Skip only when the *content* is genuinely unchanged. This used to compare
        // byte lengths, which quietly failed: an edit that swaps one value for
        // another of the same length leaves the file exactly as long, so real
        // changes looked identical and no snapshot was written. Compare the encoded
        // projects instead — and not the whole file, whose `exportedAt` differs on
        // every call and would make every comparison report a change.
        // Both sides go through the file format: it stores dates to the whole
        // second, so comparing against the live rows (sub-second dates) said
        // "changed" every time and filled the 30 slots with identical copies.
        // Only a routine write compares; a labelled one is always written, and
        // the main thread waits for it (review 21 Dec: it decoded its own file).
        let newContents = reason == nil ? SnapshotContents(data) : nil
        var replacing: URL?
        if reason == nil, let newContents, let newest = snapshotURLs().first,
           let existing = contents(of: newest) {
            if existing == newContents { return true } // unchanged since last snapshot
            // Only her repos or fits changed (a run, Hide, Keep, a filter):
            // the catalog in the newest routine file is still current, so the
            // new file takes its place instead of adding one. Fits activity
            // would otherwise use up the 30 slots of shelf history (c1c8).
            // A labelled "Before …" file is never replaced.
            if existing.sameCatalog(as: newContents), !isLabelled(newest), existing.reason == nil {
                replacing = newest
            }
        }

        // Never reuse an existing snapshot's name. Two writes can land in the
        // same instant — Remove Duplicate Repos writes its pre-delete safety
        // snapshot and the count-change observer writes the post-delete state
        // in the same runloop tick — and an atomic write to the same filename
        // would replace the safety copy with exactly what it was protecting
        // against.
        let suffix = reason == nil ? "" : labelledSuffix
        let stamp = timestamp()
        // The number goes above every file of this second, never into a gap
        // a prune left: a lower number sorts as older and would be pruned
        // straight away in a burst of writes (a bulk delete, a test).
        let sameSecond = snapshotURLs().filter { sortKey($0).hasPrefix("catalog-\(stamp)") }
        let highest = sameSecond.map { url -> Int in
            let key = sortKey(url)
            return key == "catalog-\(stamp)" ? 1 : Int(key.dropFirst("catalog-\(stamp)-".count)) ?? 1
        }.max()
        let stem = highest.map { "catalog-\(stamp)-\($0 + 1)" } ?? "catalog-\(stamp)"
        let url = backupsDirectory.appendingPathComponent("\(stem)\(suffix).json")
        do {
            try data.write(to: url, options: .atomic)
            if let replacing { try? FileManager.default.removeItem(at: replacing) }
            if let newContents { lastWritten = (url, newContents) }
            prune()
            return true
        } catch {
            #if DEBUG
            print("[reshelf] Backup write failed: \(error)")
            #endif
            return false
        }
    }

    /// What a routine snapshot compares: the catalog (rows and folders) and
    /// her repos with their fits. Read once per file, in one decode.
    struct SnapshotContents: Equatable {
        let rows: Int
        let rowFingerprint: Int
        let folders: [String]
        let myRepos: [MyRepoDTO]
        let reason: String?

        init?(_ data: Data) {
            guard let file = try? CatalogExportService.makeDecoder().decode(CatalogSnapshotDTO.self, from: data)
            else { return nil }
            rows = file.projects.count
            rowFingerprint = CatalogBackupService.fingerprint(of: file.projects)
            folders = CatalogBackupService.folderFingerprint(of: file.folders ?? [])
            myRepos = file.myRepos ?? []
            reason = file.reason
        }

        /// Same rows and folders; her repos and fits may differ.
        func sameCatalog(as other: SnapshotContents) -> Bool {
            rows == other.rows && rowFingerprint == other.rowFingerprint && folders == other.folders
        }

        static func == (a: SnapshotContents, b: SnapshotContents) -> Bool {
            a.sameCatalog(as: b) && a.myRepos == b.myRepos
        }
    }

    /// The file this app wrote last and what is in it, so the next routine
    /// snapshot compares against memory instead of decoding the newest file
    /// again. Read and written on `writeQueue` only.
    private static var lastWritten: (url: URL, contents: SnapshotContents)?

    private static func contents(of url: URL) -> SnapshotContents? {
        if let lastWritten, lastWritten.url == url { return lastWritten.contents }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return SnapshotContents(data)
    }

    /// The same file `CatalogExportService.encode` writes, from rows already
    /// copied off the models.
    private static func encode(_ rows: [CatalogProjectDTO], folders: [CatalogFolderDTO],
                               myRepos: [MyRepoDTO], reason: String?) throws -> Data {
        let payload = CatalogSnapshotDTO(
            exportedAt: Date(),
            app: "reshelf",
            version: 1,
            projectCount: rows.count,
            projects: rows,
            folders: folders,
            reason: reason,
            myRepos: myRepos
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(payload)
    }

    /// Snapshot of everything in the store right now — for a destructive action
    /// in a view that doesn't hold the whole catalog (the inspector's Delete).
    @MainActor
    @discardableResult
    static func writeSnapshot(from context: ModelContext, reason: String? = nil) -> Bool {
        let projects = (try? context.fetch(FetchDescriptor<ToolProject>())) ?? []
        let folders = (try? context.fetch(FetchDescriptor<CatalogFolder>(sortBy: [SortDescriptor(\.sortIndex)]))) ?? []
        return writeSnapshot(projects, folders: folders, reason: reason)
    }

    /// Routine snapshots stop at `maxSnapshots`. A labelled "Before …" backup
    /// is the undo point for a delete or a move, so it is not one of the 30;
    /// labelled ones stop at `maxLabelledSnapshots`. Kinds are told apart by
    /// file name. 1.16.0 wrote labelled files without the suffix: one of those
    /// is opened only when it is about to be pruned, and renamed instead.
    private static func prune() {
        let fm = FileManager.default
        let all = snapshotURLs() // newest first
        var labelled = all.filter(isLabelled)
        let routine = all.filter { !isLabelled($0) }
        for url in routine.dropFirst(maxSnapshots) {
            if reason(in: url) != nil {
                let target = url.deletingLastPathComponent()
                    .appendingPathComponent(sortKey(url) + labelledSuffix + ".json")
                if (try? fm.moveItem(at: url, to: target)) != nil {
                    labelled.append(target)
                    continue
                }
            }
            try? fm.removeItem(at: url)
        }
        labelled.sort { isNewer($0, than: $1) }
        for url in labelled.dropFirst(maxLabelledSnapshots) {
            try? fm.removeItem(at: url)
        }
    }

    /// Whether the file name says this is a labelled "Before …" backup.
    static func isLabelled(_ url: URL) -> Bool {
        url.deletingPathExtension().lastPathComponent.hasSuffix(labelledSuffix)
    }

    /// The file name without `.json` and the label suffix:
    /// `catalog-yyyy-MM-dd-HHmmss[-n]`.
    static func sortKey(_ url: URL) -> String {
        let name = url.deletingPathExtension().lastPathComponent
        return name.hasSuffix(labelledSuffix) ? String(name.dropLast(labelledSuffix.count)) : name
    }

    /// Newer first: by time stamp, then by the same-second number (`-2`,
    /// `-10`) as a number, so `-10` is newer than `-9`.
    static func isNewer(_ a: URL, than b: URL) -> Bool {
        func split(_ url: URL) -> (String, Int) {
            let key = sortKey(url)
            // "catalog-" + "yyyy-MM-dd-HHmmss" is 25 characters.
            guard key.count > 26, key.dropFirst(25).first == "-", let n = Int(key.dropFirst(26))
            else { return (key, 1) }
            return (String(key.prefix(25)), n)
        }
        let (stampA, numberA) = split(a)
        let (stampB, numberB) = split(b)
        return stampA != stampB ? stampA > stampB : numberA > numberB
    }

    // MARK: - Reading / restoring

    /// All snapshot files, newest first (filenames are timestamp-sortable).
    static func snapshotURLs() -> [URL] {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: backupsDirectory,
                                                 includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.lastPathComponent.hasPrefix("catalog-") && $0.pathExtension == "json" }
            // Not by raw file name: "…-035806.json" sorts after its
            // same-second sibling "…-035806-2.json" ("." > "-"), and "-10"
            // before "-9", so an older file passed as the newest.
            .sorted { isNewer($0, than: $1) }
    }

    /// The whole file, read and decoded once.
    static func snapshot(in url: URL) -> CatalogSnapshotDTO? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? CatalogExportService.makeDecoder().decode(CatalogSnapshotDTO.self, from: data)
    }

    static func projects(in url: URL) -> [CatalogProjectDTO] {
        guard let data = try? Data(contentsOf: url),
              let projects = try? CatalogExportService.decode(data) else { return [] }
        return projects
    }

    static func folders(in url: URL) -> [CatalogFolderDTO] {
        guard let data = try? Data(contentsOf: url),
              let folders = try? CatalogExportService.decodeFolders(data) else { return [] }
        return folders
    }

    static func reason(in url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return (try? CatalogExportService.decodeReason(data)) ?? nil
    }

    struct SnapshotSummary {
        let url: URL
        let count: Int
        let reason: String?
    }

    /// Count and label of every snapshot, newest first, without building the
    /// project rows. Reads every file: call it off the main thread.
    static func snapshotSummaries() -> [SnapshotSummary] {
        snapshotURLs().map { url in
            let header = (try? Data(contentsOf: url))
                .flatMap { try? JSONDecoder().decode(SnapshotHeader.self, from: $0) }
            return SnapshotSummary(url: url, count: header?.projects.count ?? 0, reason: header?.reason)
        }
    }

    /// Just enough of a snapshot file for the Restore list.
    private struct SnapshotHeader: Decodable {
        struct Skipped: Decodable { init(from decoder: Decoder) {} }
        let projects: [Skipped]
        let reason: String?
    }

    /// The newest snapshot that actually contains projects.
    static func latestNonEmptySnapshot() -> (url: URL, projects: [CatalogProjectDTO])? {
        for url in snapshotURLs() {
            let projects = projects(in: url)
            if !projects.isEmpty { return (url, projects) }
        }
        return nil
    }

    /// Set when the user removes the last project, so the next launch leaves
    /// the catalog empty instead of restoring the newest backup or seeding the
    /// sample repos (before, an emptied shelf always came back). Cleared as
    /// soon as the catalog has a project again, or the store is replaced.
    private static let emptiedByUserKey = "reshelf.catalogEmptiedByUser"

    static var emptiedByUser: Bool {
        UserDefaults.standard.bool(forKey: emptiedByUserKey)
    }

    static func clearEmptiedByUser() {
        UserDefaults.standard.removeObject(forKey: emptiedByUserKey)
    }

    /// Called on every project-count change while the app runs. A drop to zero
    /// mid-session is a deletion; an empty catalog at launch is not, so it
    /// never sets the flag.
    static func noteProjectCount(old: Int, new: Int) {
        if new == 0, old > 0 {
            UserDefaults.standard.set(true, forKey: emptiedByUserKey)
        } else if new > 0 {
            clearEmptiedByUser()
        }
    }

    /// Safety net: if the catalog is empty but a backup with data exists, restore
    /// it instead of letting the app seed defaults over a real (but momentarily
    /// missing) catalog. Not when the user emptied it on purpose. Returns `true`
    /// if a restore happened.
    @MainActor
    static func restoreIfCatalogEmpty(context: ModelContext) -> EmptyCatalogRestore {
        let count = (try? context.fetchCount(FetchDescriptor<ToolProject>())) ?? 0
        guard count == 0, !emptiedByUser, let snapshot = latestNonEmptySnapshot() else { return .notNeeded }

        let file = self.snapshot(in: snapshot.url)
        // Not saved (CatalogSave has said so): nothing else changes, and launch
        // does not say it restored (review 21 Dec). No sample repos either, or
        // the next launch would see a shelf and never restore.
        guard CatalogImportService.merge(snapshot.projects, folders: file?.folders ?? [], into: context) > 0
        else { return .failed }
        if let file {
            _ = myReposRestorer(file.myRepos ?? [], context)
            SidebarLayout.applyIfPresent(file)
        }
        #if DEBUG
        print("[reshelf] Catalog was empty — restored \(snapshot.projects.count) repos from \(snapshot.url.lastPathComponent)")
        #endif
        return .restored
    }

    /// What launch did with an empty catalog.
    enum EmptyCatalogRestore {
        /// Not empty, emptied on purpose, or no backup with repos: sample repos may go in.
        case notNeeded
        case restored
        /// A backup was there but could not be saved into the catalog.
        case failed
    }

    /// Restores a chosen snapshot: adds the projects the catalog is missing
    /// (matched by GitHub URL, then id) and, with `puttingBackChanges`, gives
    /// the ones it still has their backed-up version again. A backup of the
    /// current state is written first, so a restore can itself be undone.
    @MainActor
    @discardableResult
    static func restore(from url: URL, puttingBackChanges: Bool, into context: ModelContext,
                        snapshotDate: String) -> CatalogImportService.Result {
        // One read and one decode (review C, F6: the file was read three
        // times and decoded five).
        let snapshot = snapshot(in: url)
        let incoming = snapshot?.projects ?? []
        let myRepos = snapshot?.myRepos ?? []
        // A labelled backup of an empty shelf still holds My Repos (F20).
        guard let snapshot, !incoming.isEmpty || !myRepos.isEmpty else { return .init(added: 0, updated: 0, skipped: 0) }
        let recorded = snapshot.recordedFolders
        var result = CatalogImportService.restore(incoming, folders: snapshot.folders ?? [],
                                                  puttingBackChanges: puttingBackChanges, into: context,
                                                  backupReason: "Before restoring the backup from \(snapshotDate)",
                                                  foldersWereRecorded: recorded)
        // A failed backup or save changes nothing more: My Repos and the
        // sidebar order stay as they are (review 21 Dec).
        if result.backupFailed || result.saveFailed { return result }
        let back = myReposRestorer(myRepos, context)
        result.myRepos = back.repos
        result.myRepoFits = back.fits
        SidebarLayout.applyIfPresent(snapshot)
        return result
    }

    /// What Restore says when it is done (second look 2: a restore that put
    /// back only My Repos said "Nothing to restore").
    static func restoreMessage(_ result: CatalogImportService.Result) -> String {
        if result.backupFailed {
            return "Nothing was restored: the backup taken first couldn't be written to ~/reshelf/backups. Check that the disk has free space."
        } else if result.saveFailed && result.added > 0 {
            return "Added back \(result.added), but the changes to put back couldn't be saved. Check that the disk has free space, then restore again."
        } else if result.saveFailed {
            return "Nothing was restored: the catalog couldn't be saved. Check that the disk has free space."
        } else if result.added == 0 && result.updated == 0 && result.myRepos == 0 {
            return "Nothing to restore: your catalog already matches this backup."
        }
        var parts: [String] = []
        if result.added > 0 { parts.append("added back \(result.added)") }
        if result.updated > 0 { parts.append("put back \(result.updated)") }
        if result.myRepos > 0 { parts.append(myReposPhrase(result.myRepos, fits: result.myRepoFits, verb: "put back")) }
        return "Done: " + parts.joined(separator: ", ") + ". The catalog as it was just before is backed up too."
    }

    /// The Restore sheet's preview of a backup.
    static func restorePreview(missing: Int, changed: Int, myRepos: Int, myRepoFits: Int,
                               puttingBackChanges: Bool) -> String {
        var missingText = missing == 0
            ? "Nothing is missing from your catalog."
            : "Adds back \(missing) repo\(missing == 1 ? "" : "s") your catalog no longer has."
        if myRepos > 0 {
            let mine = myReposPhrase(myRepos, fits: myRepoFits, verb: "puts back")
            missingText = missing == 0
                ? "No shelf repo is missing; " + mine + "."
                : missingText + " Also " + mine + "."
        }
        let changedText: String
        if changed == 0 {
            changedText = "No repo you still have differs from this backup."
        } else if puttingBackChanges {
            changedText = changed == 1
                ? "Puts back 1 changed repo as it was (shelf, tags, notes, folder). Repos added since stay."
                : "Puts back \(changed) changed repos as they were (shelf, tags, notes, folder). Repos added since stay."
        } else {
            changedText = "\(changed) repo\(changed == 1 ? "" : "s") changed since; turn this on to put them back."
        }
        return missingText + " " + changedText
    }

    private static func myReposPhrase(_ repos: Int, fits: Int, verb: String) -> String {
        "\(verb) \(repos) of your repos under My Repos"
            + (fits > 0 ? " with \(fits) fit\(fits == 1 ? "" : "s")" : "")
    }

    // MARK: - Helpers

    /// A content digest of the rows only — deliberately excludes the snapshot
    /// wrapper, whose `exportedAt` changes on every encode.
    fileprivate static func fingerprint(of rows: [CatalogProjectDTO]) -> Int {
        var hasher = Hasher()
        for row in rows.sorted(by: { $0.id < $1.id }) {
            hasher.combine(row.id)
            hasher.combine(row.name)
            hasher.combine(row.status)
            hasher.combine(row.category)
            hasher.combine(row.stars)
            hasher.combine(row.notes)
            hasher.combine(row.personalNote)
            hasher.combine(row.tags)
            hasher.combine(row.useCases)
            hasher.combine(row.fitScore)
            hasher.combine(row.fitScoreSetByUser)
            hasher.combine(row.githubURL)
            hasher.combine(row.lastUpdatedDate)
            hasher.combine(row.lastCheckedDate)
            // Every remaining exported field. Anything the snapshot stores but
            // the fingerprint skips is a field whose edits are never backed up —
            // and that a restore then silently reverts.
            hasher.combine(row.shortDescription)
            hasher.combine(row.longDescription)
            hasher.combine(row.websiteURL)
            hasher.combine(row.license)
            hasher.combine(row.isLocalFirst)
            hasher.combine(row.isSelfHosted)
            hasher.combine(row.addedDate)
            // Moving a project between folders is a real change — without this,
            // a regrouped catalog would look identical and no snapshot would be
            // written, which is the exact bug the content comparison replaced
            // byte-length checking to fix.
            hasher.combine(row.folderID)
            hasher.combine(row.likesUI)
            hasher.combine(row.usedIn)
        }
        return hasher.finalize()
    }

    fileprivate static func folderFingerprint(of folders: [CatalogFolderDTO]) -> [String] {
        folders.map { "\($0.id)|\($0.name)|\($0.sortIndex)" }.sorted()
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return formatter.string(from: Date())
    }
}
