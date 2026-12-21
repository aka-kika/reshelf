import Foundation
import SwiftData

var failures = 0
func check(_ name: String, _ ok: Bool) {
    print((ok ? "PASS: " : "FAIL: ") + name)
    if !ok { failures += 1 }
}

struct DiskFull: Error {}

let backups = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try? FileManager.default.removeItem(at: backups)
CatalogBackupService.backupsDirectoryOverride = backups

@MainActor
func makeContext() throws -> ModelContext {
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = try ModelContainer(for: ToolProject.self, CatalogFolder.self, configurations: config)
    return ModelContext(container)
}

@MainActor
func all(_ context: ModelContext) -> [ToolProject] {
    (try? context.fetch(FetchDescriptor<ToolProject>())) ?? []
}

@MainActor
func run() throws {
    // 1. Folders: create, rename and assign put back what is on disk.
    let ctx = try makeContext()
    let repo = ToolProject(name: "alpha", githubURL: "https://github.com/test/alpha", status: .collector)
    ctx.insert(repo)
    try ctx.save()
    let keep = CatalogFolderService.create(name: "Keep", in: ctx)
    check("a folder is made when the save works", keep != nil)
    CatalogSave.failureForTesting = DiskFull()
    check("a failed save makes no folder",
          CatalogFolderService.create(name: "Lost", in: ctx) == nil
          && CatalogFolderService.folders(in: ctx).map(\.name) == ["Keep"])
    if let keep {
        _ = CatalogFolderService.rename(keep, to: "Renamed", in: ctx)
        check("a failed rename keeps the old name", keep.name == "Keep")
        check("a failed assign says so and leaves the repo out",
              !CatalogFolderService.assign([repo], to: keep, in: ctx) && repo.folderID == nil)
    }
    CatalogSave.failureForTesting = nil

    // 2. Import: folders and repos are saved together or not at all.
    let ctx2 = try makeContext()
    let source = CatalogFolder(name: "Photos", sortIndex: 0)
    let incoming = ToolProject(name: "incoming", githubURL: "https://github.com/test/incoming", status: .topShelf)
    incoming.folderID = source.id
    let plan = CatalogImportService.plan(rows: [CatalogProjectDTO(incoming)], folders: [CatalogFolderDTO(source)],
                                         sourceURL: URL(fileURLWithPath: "/x.json"), context: ctx2)
    CatalogSave.failureForTesting = DiskFull()
    let failed = CatalogImportService.apply(plan, updatingExisting: false, into: ctx2)
    CatalogSave.failureForTesting = nil
    check("a failed import leaves no repo and no empty folder",
          failed.saveFailed && all(ctx2).isEmpty && CatalogFolderService.folders(in: ctx2).isEmpty)
    let done = CatalogImportService.apply(plan, updatingExisting: false, into: ctx2)
    let photos = CatalogFolderService.folders(in: ctx2).first
    check("the same import works once the disk has room",
          done.added == 1 && photos?.name == "Photos" && all(ctx2).first?.folderID == photos?.id)

    // 3. An empty catalog at launch: a failed restore says so, puts back no
    // My Repos and lets no sample repos in.
    var restorerRan = false
    CatalogBackupService.myReposRestorer = { _, _ in restorerRan = true; return (0, 0) }
    CatalogBackupService.clearEmptiedByUser()
    CatalogBackupService.writeSnapshot(all(ctx2), folders: CatalogFolderService.folders(in: ctx2), reason: "Before x")
    let ctx3 = try makeContext()
    CatalogSave.failureForTesting = DiskFull()
    let outcome = CatalogBackupService.restoreIfCatalogEmpty(context: ctx3)
    CatalogSave.failureForTesting = nil
    check("a restore that cannot be saved says failed", outcome == .failed)
    check("and changes nothing else", all(ctx3).isEmpty && !restorerRan)
    check("it works once the disk has room",
          CatalogBackupService.restoreIfCatalogEmpty(context: ctx3) == .restored && all(ctx3).count == 1 && restorerRan)
}

MainActor.assumeIsolated {
    do { try run() } catch { check("setup: \(error)", false) }
}
try? FileManager.default.removeItem(at: backups)
exit(failures == 0 ? 0 : 1)
