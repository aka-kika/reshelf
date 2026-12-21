import Foundation
import SwiftData

/// Every folder mutation goes through here.
///
/// The rule that matters: `delete` clears membership and removes the folder. It
/// must never touch a project's shelf, clone, notes or anything else. Deleting a
/// container does not delete its contents.
enum CatalogFolderService {

    static func folders(in context: ModelContext) -> [CatalogFolder] {
        let all = (try? context.fetch(FetchDescriptor<CatalogFolder>())) ?? []
        return all.sorted {
            $0.sortIndex == $1.sortIndex
                ? $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                : $0.sortIndex < $1.sortIndex
        }
    }

    /// Creates a folder, or returns the existing one when the name is already
    /// taken — case-insensitively, so "Photos" and "photos" are one folder.
    /// Returns nil for a blank name.
    @discardableResult
    static func create(name: String, in context: ModelContext) -> CatalogFolder? {
        guard let (folder, isNew) = findOrInsert(name: name, in: context) else { return nil }
        guard isNew else { return folder }
        // Not saved (CatalogSave has said so): no folder, as on disk (review 21 Dec).
        guard CatalogSave.save(context) else {
            context.rollback()
            return nil
        }
        return folder
    }

    /// The folder with this name (case ignored), or a new one inserted and not
    /// saved yet, for a caller that saves it together with the rest of its
    /// change (import: one save, so one rollback takes both back).
    static func findOrInsert(name: String, in context: ModelContext) -> (folder: CatalogFolder, isNew: Bool)? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let all = folders(in: context)
        if let existing = all.first(where: {
            $0.name.compare(trimmed, options: .caseInsensitive) == .orderedSame
        }) {
            return (existing, false)
        }
        let next = (all.map(\.sortIndex).max() ?? -1) + 1
        let folder = CatalogFolder(name: trimmed, sortIndex: next)
        context.insert(folder)
        return (folder, true)
    }

    /// `false` when the name is blank or another folder already has it,
    /// ignoring case, same as create. The folder is left unchanged.
    @discardableResult
    static func rename(_ folder: CatalogFolder, to name: String, in context: ModelContext) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if folders(in: context).contains(where: {
            $0.id != folder.id && $0.name.compare(trimmed, options: .caseInsensitive) == .orderedSame
        }) {
            return false
        }
        folder.name = trimmed
        // Not saved: the old name comes back. Still `true`, so the caller does
        // not add "That folder name is already used" to CatalogSave's alert.
        if !CatalogSave.save(context) { context.rollback() }
        return true
    }

    /// Removes the folder and clears membership. Returns how many projects were
    /// ungrouped. `nil` means nothing changed: the safety backup could not be
    /// written (`backupFailed` runs, so the caller can say so) or the save
    /// failed (CatalogSave already said so).
    @discardableResult
    static func delete(_ folder: CatalogFolder, in context: ModelContext,
                       backupFailed: () -> Void = {}) -> Int? {
        let projects = (try? context.fetch(FetchDescriptor<ToolProject>())) ?? []
        guard CatalogBackupService.writeSnapshot(
            projects, folders: folders(in: context),
            reason: "Before deleting folder \(folder.name)") else {
            backupFailed()
            return nil
        }
        let members = self.projects(in: folder, context: context)
        for project in members {
            project.folderID = nil          // and nothing else
        }
        context.delete(folder)
        // Not saved (CatalogSave already said so): put the folder back, so the
        // sidebar keeps showing what is on disk.
        guard CatalogSave.save(context) else {
            context.rollback()
            return nil
        }
        return members.count
    }

    /// Bulk assign — one save for the whole batch rather than one per project.
    /// Pass nil to remove the projects from whatever folder they're in.
    /// `false` when the save failed: the folders are put back as on disk.
    @discardableResult
    static func assign(_ projects: [ToolProject], to folder: CatalogFolder?, in context: ModelContext) -> Bool {
        for project in projects {
            project.folderID = folder?.id
        }
        guard CatalogSave.save(context) else {
            context.rollback()
            return false
        }
        return true
    }

    static func projects(in folder: CatalogFolder, context: ModelContext) -> [ToolProject] {
        let id = folder.id
        let descriptor = FetchDescriptor<ToolProject>(
            predicate: #Predicate { $0.folderID == id },
            sortBy: [SortDescriptor(\.name)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    static func projectCount(for folder: CatalogFolder, in context: ModelContext) -> Int {
        let id = folder.id
        let descriptor = FetchDescriptor<ToolProject>(predicate: #Predicate { $0.folderID == id })
        return (try? context.fetchCount(descriptor)) ?? 0
    }
}
