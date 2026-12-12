import Foundation
import AppKit
import UniformTypeIdentifiers

/// Flat, stable JSON shape for one project. Decoupled from the SwiftData model
/// so future schema changes don't silently alter the format. Shared by manual
/// JSON export *and* the automatic backups, so a backup is a valid export and
/// vice-versa.
struct CatalogProjectDTO: Codable {
    var id: String
    var name: String
    var shortDescription: String
    var longDescription: String
    var githubURL: String
    var websiteURL: String
    var category: String
    var status: String
    var license: String
    var stars: String
    var tags: [String]
    var useCases: [String]
    var notes: String
    /// The human-written "why I saved this". Optional because exports written
    /// before this field existed have no key for it — decoding those must not
    /// fail, and importing one must not blank out a note already on the project.
    var personalNote: String?
    var fitScore: Int
    /// Optional: exports from before auto-fit have no key. Back then every
    /// score was either the untouched default (3) or set by hand.
    var fitScoreSetByUser: Bool?
    var addedDate: Date
    var lastCheckedDate: Date?
    /// Optional for the same reason as `personalNote`: exports written
    /// before the field existed have no key for it.
    var lastUpdatedDate: Date?
    var isLocalFirst: Bool
    var isSelfHosted: Bool
    /// The folder this project was in on the exporting machine. Not applied
    /// directly on import — ids diverge between machines, so
    /// `CatalogImportService` remaps it against the local folder table.
    var folderID: String?
    /// Round 3. Optional: older files have no key, and importing one must not
    /// clear a mark or a Used record made on this Mac.
    var likesUI: Bool?
    var usedIn: [String]?

    init(_ p: ToolProject) {
        id = p.id.uuidString
        name = p.name
        shortDescription = p.shortDescription
        longDescription = p.longDescription
        githubURL = p.githubURL
        websiteURL = p.websiteURL
        category = p.category
        status = p.status.rawValue
        license = p.license
        stars = p.stars
        tags = p.tags
        useCases = p.useCases
        notes = p.notes
        personalNote = p.personalNote
        fitScore = p.fitScore
        fitScoreSetByUser = p.fitScoreSetByUser
        addedDate = p.addedDate
        lastCheckedDate = p.lastCheckedDate
        lastUpdatedDate = p.lastUpdatedDate
        isLocalFirst = p.isLocalFirst
        isSelfHosted = p.isSelfHosted
        folderID = p.folderID?.uuidString
        likesUI = p.likesUI
        usedIn = p.usedIn
    }

    private var resolvedFitScoreSetByUser: Bool {
        fitScoreSetByUser ?? (fitScore != 3 && fitScore != 0)
    }

    /// Rebuilds a `ToolProject` from a snapshot row (for restore/import).
    func makeToolProject() -> ToolProject {
        let project = ToolProject(
            name: name,
            shortDescription: shortDescription,
            longDescription: longDescription,
            githubURL: githubURL,
            websiteURL: websiteURL,
            category: category,
            status: ProjectStatus(rawValue: status) ?? .collector,
            license: license,
            stars: stars,
            tags: tags,
            useCases: useCases,
            notes: notes,
            personalNote: personalNote ?? "",
            fitScore: fitScore,
            addedDate: addedDate,
            lastUpdatedDate: lastUpdatedDate,
            isLocalFirst: isLocalFirst,
            isSelfHosted: isSelfHosted
        )
        if let uuid = UUID(uuidString: id) { project.id = uuid }
        project.lastCheckedDate = lastCheckedDate
        project.fitScoreSetByUser = resolvedFitScoreSetByUser
        project.likesUI = likesUI ?? false
        project.usedIn = usedIn ?? []
        return project
    }

    /// Overwrites an existing project with this row's values — used when an
    /// import is told to update projects the catalog already has. Deliberately
    /// leaves `id` and `iconData` alone: the local identity and the cached icon
    /// aren't part of the exported snapshot, and clobbering them would churn
    /// selection state and drop artwork the file can't restore.
    func apply(to project: ToolProject) {
        project.name = name
        project.shortDescription = shortDescription
        project.longDescription = longDescription
        project.githubURL = githubURL
        project.websiteURL = websiteURL
        project.category = category
        project.status = ProjectStatus(rawValue: status) ?? project.status
        project.license = license
        project.stars = stars
        project.tags = tags
        project.useCases = useCases
        project.notes = notes
        // Only when the file actually carries one — an older export with no
        // personalNote key must not erase a note written on this machine.
        if let personalNote { project.personalNote = personalNote }
        project.fitScore = fitScore
        project.fitScoreSetByUser = resolvedFitScoreSetByUser
        project.addedDate = addedDate
        project.lastCheckedDate = lastCheckedDate
        if let lastUpdatedDate { project.lastUpdatedDate = lastUpdatedDate }
        project.isLocalFirst = isLocalFirst
        project.isSelfHosted = isSelfHosted
        if let likesUI { project.likesUI = likesUI }
        // Joined, never replaced: an older export must not erase a record an
        // agent made since (its thank-you line is still in that project).
        if let usedIn { project.usedIn = DuplicateMerge.union(project.usedIn, usedIn) }
    }

    /// Restore from Backup's "put back changes": only the shelf, the tags,
    /// the notes (including why I saved this) and, separately, the folder.
    /// Name, links, description and category stay as they are now.
    func applyPutBack(to project: ToolProject) {
        if let shelf = ProjectStatus(rawValue: status) { project.status = shelf }
        project.tags = tags
        project.notes = notes
        if let personalNote { project.personalNote = personalNote }
        if let likesUI { project.likesUI = likesUI }
        if let usedIn { project.usedIn = usedIn }
    }

    /// Whether put-back would change the shelf, tags or notes. Folder membership
    /// is compared by the caller, because it lives on another record.
    func putBackDiffers(from project: ToolProject) -> Bool {
        let shelf = ProjectStatus(rawValue: status) ?? project.status
        return shelf != project.status
            || tags != project.tags
            || notes != project.notes
            || (personalNote.map { $0 != project.personalNote } ?? false)
            || (likesUI.map { $0 != project.likesUI } ?? false)
            || (usedIn.map { $0 != project.usedIn } ?? false)
    }

    /// True when `apply(to:)` would change something the user can see, so a
    /// restore can count (and touch) only the repos that really differ. Dates
    /// compare to the whole second: the file stores no finer.
    func differs(from project: ToolProject) -> Bool {
        func sameDate(_ a: Date?, _ b: Date?) -> Bool {
            switch (a, b) {
            case (nil, nil): return true
            case let (a?, b?): return Int(a.timeIntervalSince1970) == Int(b.timeIntervalSince1970)
            default: return false
            }
        }
        return name != project.name
            || shortDescription != project.shortDescription
            || longDescription != project.longDescription
            || githubURL != project.githubURL
            || websiteURL != project.websiteURL
            || category != project.category
            || (ProjectStatus(rawValue: status) ?? project.status) != project.status
            || license != project.license
            || stars != project.stars
            || tags != project.tags
            || useCases != project.useCases
            || notes != project.notes
            || (personalNote.map { $0 != project.personalNote } ?? false)
            || isLocalFirst != project.isLocalFirst
            || isSelfHosted != project.isSelfHosted
            || (likesUI.map { $0 != project.likesUI } ?? false)
            || (usedIn.map { !Set($0.map { $0.lowercased() }).isSubset(of: project.usedIn.map { $0.lowercased() }) } ?? false)
            || !sameDate(addedDate, project.addedDate)
            || !sameDate(lastCheckedDate, project.lastCheckedDate)
            || (lastUpdatedDate.map { !sameDate($0, project.lastUpdatedDate) } ?? false)
    }
}

/// One folder in an export. Travels with the catalog so the grouping survives
/// the trip to another machine — the gap `personalNote` and `lastUpdatedDate`
/// each had to be fixed for after the fact.
struct CatalogFolderDTO: Codable {
    var id: String
    var name: String
    var createdAt: Date
    var sortIndex: Int

    init(_ f: CatalogFolder) {
        id = f.id.uuidString
        name = f.name
        createdAt = f.createdAt
        sortIndex = f.sortIndex
    }
}

/// One of Kika's repos with its saved fits, as backups, exports and the
/// reshelf skill's `shelf.py fits` read them.
struct MyRepoDTO: Codable, Equatable {
    var fullName: String
    var githubURL: String
    var summary: String
    var addedAt: Date
    var sortIndex: Int
    var lastRunAt: Date?
    var previousRunAt: Date?
    var lastRunNote: String
    var fits: [RepoFitDTO]
    /// Nil in files from 1.17.0 (35).
    var language: String? = nil
    /// Its own Fits filter (`FitSettings` JSON); nil or empty = the main one.
    var fitSettings: String? = nil
}

struct RepoFitDTO: Codable, Equatable {
    /// `owner/repo`, lowercased (the catalog row's GitHub key).
    var repo: String
    /// Name, link and shelf of the catalog row when the file was written, so
    /// a reader needs no second lookup. Empty when the row is gone.
    var name: String
    var githubURL: String
    var shelf: String
    var rank: Int
    var why: String
    var isNew: Bool
    var isHidden: Bool
    /// Nil in files from 1.17.0 (35), before fits had scores.
    var score: Double? = nil
    /// Kept with Keep; pushed off by the last run ("made room"). Nil = false.
    var isPinned: Bool? = nil
    var isBumped: Bool? = nil
}

/// The sidebar's sections in her order, and the ones she hid (Settings >
/// General > Sidebar, Kika, 10 Nov: "reorder the side bar like inspector").
/// Kept in UserDefaults; backups and exports carry it when it is not the
/// default, and Restore and Import put it back.
struct SidebarLayout: Codable, Equatable {
    /// The same names as `SidebarSection` (raw values).
    static let sections = ["Library", "My Repos", "Folders", "Categories", "Tags"]
    /// Library holds All Repos and the shelves: it can move, not hide.
    static let alwaysShown: Set<String> = ["Library"]
    static let storageKey = "reshelf.sidebar.layout"

    var order: [String] = sections
    var hidden: [String] = []

    /// Unknown names out, missing ones appended in their default place.
    var normalized: SidebarLayout {
        var seen = Set<String>()
        var out = order.filter { Self.sections.contains($0) && seen.insert($0).inserted }
        for name in Self.sections where !out.contains(name) { out.append(name) }
        let hide = Set(hidden).intersection(Self.sections).subtracting(Self.alwaysShown)
        return SidebarLayout(order: out, hidden: Self.sections.filter { hide.contains($0) })
    }

    var visibleOrder: [String] { let n = normalized; return n.order.filter { !n.hidden.contains($0) } }
    var isDefault: Bool { normalized == SidebarLayout() }

    static func current(_ defaults: UserDefaults = .standard) -> SidebarLayout {
        guard let json = defaults.string(forKey: storageKey),
              let layout = try? JSONDecoder().decode(SidebarLayout.self, from: Data(json.utf8))
        else { return SidebarLayout() }
        return layout.normalized
    }

    /// Saves it; the default removes the key (Reset).
    func save(_ defaults: UserDefaults = .standard) {
        let n = normalized
        if n.isDefault {
            defaults.removeObject(forKey: Self.storageKey)
        } else if let data = try? JSONEncoder().encode(n), let json = String(data: data, encoding: .utf8) {
            defaults.set(json, forKey: Self.storageKey)
        }
    }

    /// For a backup or export: nil when it is the default.
    static func forSnapshot(_ defaults: UserDefaults = .standard) -> SidebarLayout? {
        let layout = current(defaults)
        return layout.isDefault ? nil : layout
    }

    /// Restore and Import: puts a file's layout back when it has one.
    static func applyIfPresent(_ data: Data, to defaults: UserDefaults = .standard) {
        guard let snapshot = try? CatalogExportService.makeDecoder().decode(CatalogSnapshotDTO.self, from: data) else { return }
        applyIfPresent(snapshot, to: defaults)
    }

    /// The same, for a file already decoded.
    static func applyIfPresent(_ snapshot: CatalogSnapshotDTO, to defaults: UserDefaults = .standard) {
        guard let layout = snapshot.sidebarLayout else { return }
        layout.save(defaults)
    }
}

struct CatalogSnapshotDTO: Codable {
    var exportedAt: Date
    var app: String
    var version: Int
    var projectCount: Int
    var projects: [CatalogProjectDTO]
    /// Nil only for a file written before folders existed. An empty list means
    /// this backup recorded folders and none of its repos were in one.
    var folders: [CatalogFolderDTO]?
    /// True when the file has a `folders` key, including an empty list.
    var recordedFolders: Bool = false
    /// What a backup was taken before ("Before moving 12 repos to Yard Sale"),
    /// shown in Restore from Backup so the right one is easy to pick. Nil for
    /// routine snapshots and manual exports.
    var reason: String?
    /// Kika's own repos and their saved fits (Project fits, 10 Nov). Nil for
    /// a file written before they existed.
    var myRepos: [MyRepoDTO]?
    /// Her sidebar order and hidden sections; nil = the default (or an older file).
    var sidebarLayout: SidebarLayout?

    enum CodingKeys: String, CodingKey {
        case exportedAt, app, version, projectCount, projects, folders, reason, myRepos, sidebarLayout
    }

    init(exportedAt: Date, app: String, version: Int, projectCount: Int,
         projects: [CatalogProjectDTO], folders: [CatalogFolderDTO]?, reason: String?,
         myRepos: [MyRepoDTO]? = nil, sidebarLayout: SidebarLayout? = SidebarLayout.forSnapshot()) {
        self.exportedAt = exportedAt
        self.app = app
        self.version = version
        self.projectCount = projectCount
        self.projects = projects
        self.folders = folders
        self.recordedFolders = true
        self.reason = reason
        self.myRepos = myRepos
        self.sidebarLayout = sidebarLayout
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        exportedAt = try container.decode(Date.self, forKey: .exportedAt)
        app = try container.decode(String.self, forKey: .app)
        version = try container.decode(Int.self, forKey: .version)
        projectCount = try container.decode(Int.self, forKey: .projectCount)
        projects = try container.decode([CatalogProjectDTO].self, forKey: .projects)
        recordedFolders = container.contains(.folders)
        folders = try container.decodeIfPresent([CatalogFolderDTO].self, forKey: .folders)
        reason = try container.decodeIfPresent(String.self, forKey: .reason)
        myRepos = try container.decodeIfPresent([MyRepoDTO].self, forKey: .myRepos)
        sidebarLayout = try? container.decodeIfPresent(SidebarLayout.self, forKey: .sidebarLayout)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(exportedAt, forKey: .exportedAt)
        try container.encode(app, forKey: .app)
        try container.encode(version, forKey: .version)
        try container.encode(projectCount, forKey: .projectCount)
        try container.encode(projects, forKey: .projects)
        // A missing key is an old file. Put-back must not read that as
        // "these repos were in no folder".
        try container.encode(folders ?? [], forKey: .folders)
        try container.encodeIfPresent(reason, forKey: .reason)
        if let myRepos, !myRepos.isEmpty { try container.encode(myRepos, forKey: .myRepos) }
        try container.encodeIfPresent(sidebarLayout, forKey: .sidebarLayout)
    }
}

/// Exports the catalog (`ToolProject`s) to a portable JSON file the user picks
/// via a save panel. Binary icon data is intentionally omitted — the export is a
/// human-readable, re-importable snapshot of the catalog's metadata.
enum CatalogExportService {

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// Encodes the given projects to pretty-printed, ISO-8601-dated JSON.
    static func encode(_ projects: [ToolProject], folders: [CatalogFolder] = [], reason: String? = nil,
                       myRepos: [MyRepoDTO]? = nil) throws -> Data {
        let payload = CatalogSnapshotDTO(
            exportedAt: Date(),
            app: "reshelf",
            version: 1,
            projectCount: projects.count,
            projects: projects.map(CatalogProjectDTO.init),
            folders: folders.map(CatalogFolderDTO.init),
            reason: reason,
            myRepos: myRepos
        )
        return try makeEncoder().encode(payload)
    }

    /// Decodes a snapshot/export JSON back into project rows.
    static func decode(_ data: Data) throws -> [CatalogProjectDTO] {
        try makeDecoder().decode(CatalogSnapshotDTO.self, from: data).projects
    }

    /// The label a backup was written with, if any.
    static func decodeReason(_ data: Data) throws -> String? {
        try makeDecoder().decode(CatalogSnapshotDTO.self, from: data).reason
    }

    /// The folders in a snapshot/export. Empty for files written before folders
    /// existed.
    static func decodeFolders(_ data: Data) throws -> [CatalogFolderDTO] {
        try makeDecoder().decode(CatalogSnapshotDTO.self, from: data).folders ?? []
    }

    /// Kika's repos and their fits in a snapshot/export. Empty for files
    /// written before Project fits.
    static func decodeMyRepos(_ data: Data) throws -> [MyRepoDTO] {
        try makeDecoder().decode(CatalogSnapshotDTO.self, from: data).myRepos ?? []
    }

    /// False for a backup written before the catalog had folders.
    static func didRecordFolders(_ data: Data) throws -> Bool {
        try makeDecoder().decode(CatalogSnapshotDTO.self, from: data).recordedFolders
    }

    /// Presents a save panel and writes the catalog JSON. Shows an alert on failure.
    /// Must be called on the main thread (it drives AppKit panels).
    @MainActor
    static func presentExportPanel(projects: [ToolProject], folders: [CatalogFolder] = [],
                                   myRepos: [MyRepoDTO] = []) {
        let panel = NSSavePanel()
        panel.title = "Export Catalog"
        panel.message = "Save your reshelf catalog as JSON."
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = defaultFilename()
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let data = try encode(projects, folders: folders, myRepos: myRepos)
            try data.write(to: url, options: .atomic)
        } catch {
            presentFailureAlert(error)
        }
    }

    private static func defaultFilename() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return "reshelf-catalog-\(formatter.string(from: Date())).json"
    }

    @MainActor
    private static func presentFailureAlert(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Couldn't Export Catalog"
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
