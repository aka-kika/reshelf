import Foundation
import SwiftData

@Model
final class ToolProject {
    var id: UUID = UUID()
    var name: String = ""
    var shortDescription: String = ""
    var longDescription: String = ""
    var githubURL: String = ""
    var websiteURL: String = ""
    var category: String = ""
    var statusRaw: String = ProjectStatus.defaultStatus.rawValue
    var license: String = ""
    var stars: String = ""
    var tags: [String] = []
    var useCases: [String] = []
    var notes: String = ""
    /// Kika's own "why I saved this" — never written by AI or automation.
    var personalNote: String = ""
    /// Personal Fit was removed from the UI in 1.13.1. The two fields stay because
    /// export/backup files carry them and older reshelf versions require them when
    /// importing; nothing in the app writes them anymore.
    var fitScore: Int = 0
    var fitScoreSetByUser: Bool = false
    var addedDate: Date = Date()
    var lastCheckedDate: Date?
    /// When the *upstream project* last changed — GitHub's `pushed_at`, or the
    /// clone's own last commit date when it's on disk. Distinct from
    /// `lastCheckedDate` (when *you* last looked) and `addedDate` (when you
    /// shelved it). Optional because older rows predate the field and only fill
    /// in on capture, refresh, or backfill.
    var lastUpdatedDate: Date?
    /// The folder this project belongs to, if any. A plain id rather than a
    /// SwiftData relationship: membership is one-directional, and a relationship
    /// would make deleting a folder a cascade decision instead of a field being
    /// cleared — which is exactly the behaviour we must not have.
    var folderID: UUID?

    var isLocalFirst: Bool = false
    var isSelfHosted: Bool = false
    /// The UI mark (round 3, Kika: "only mark the ones I like the UI"): she
    /// likes how its app looks, so agents study its look first. Set by hand only.
    var likesUI: Bool = false
    /// Her projects that borrowed code from it ("Localpen"), with a thank-you
    /// line in their ACKNOWLEDGEMENTS.md. Set by the reshelf skill (through
    /// `UsedInbox`) or by hand; Reshelfed in the sidebar counts these repos.
    var usedIn: [String] = []
    @Attribute(.externalStorage) var iconData: Data?

    var status: ProjectStatus {
        get { ProjectStatus(rawValue: statusRaw) ?? .collector }
        set { statusRaw = newValue.rawValue }
    }

    init(name: String = "",
         shortDescription: String = "",
         longDescription: String = "",
         githubURL: String = "",
         websiteURL: String = "",
         category: String = "",
         status: ProjectStatus = .collector,
         license: String = "",
         stars: String = "",
         tags: [String] = [],
         useCases: [String] = [],
         notes: String = "",
         personalNote: String = "",
         fitScore: Int = 0,
         addedDate: Date = Date(),
         lastUpdatedDate: Date? = nil,
         folderID: UUID? = nil,
         isLocalFirst: Bool = false,
         isSelfHosted: Bool = false) {
        self.id = UUID()
        self.name = name
        self.shortDescription = shortDescription
        self.longDescription = longDescription
        self.githubURL = githubURL
        self.websiteURL = websiteURL
        self.category = category
        self.statusRaw = status.rawValue
        self.license = license
        self.stars = stars
        self.tags = tags
        self.useCases = useCases
        self.notes = notes
        self.personalNote = personalNote
        self.fitScore = fitScore
        self.addedDate = addedDate
        self.lastUpdatedDate = lastUpdatedDate
        self.folderID = folderID
        self.isLocalFirst = isLocalFirst
        self.isSelfHosted = isSelfHosted
    }

    var isUsed: Bool { !usedIn.isEmpty }

    /// Why she saved it, without the spaces and line breaks around it. Empty
    /// means no note: one erased down to a line break still showed the note
    /// mark (Kika, 31 Dec).
    var whySaved: String { personalNote.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Whether it is used in this project of hers (by name, any case).
    func isUsed(in project: String) -> Bool {
        usedIn.contains { $0.caseInsensitiveCompare(project) == .orderedSame }
    }

    func matchesSearch(_ query: String) -> Bool {
        let q = query.lowercased()
        return name.lowercased().contains(q)
            || shortDescription.lowercased().contains(q)
            || longDescription.lowercased().contains(q)
            || category.lowercased().contains(q)
            || githubURL.lowercased().contains(q)
            || websiteURL.lowercased().contains(q)
            || tags.contains(where: { $0.lowercased().contains(q) })
            || notes.lowercased().contains(q)
            || personalNote.lowercased().contains(q)
            || useCases.contains(where: { $0.lowercased().contains(q) })
    }
}

/// The search panel's text, lower-cased once per repo when the panel opens:
/// a key press then only looks, with the same rule as `matchesSearch` (each
/// field on its own, so no match spans two fields). Before, every key press
/// lower-cased ten fields of every repo (review C, M5).
struct CatalogSearchIndex {
    private let rows: [(project: ToolProject, fields: [String])]
    /// `CatalogSave.revision` when it was built: a save while the panel is
    /// open (Refresh Info, an edit) makes it stale (second look 5).
    let revision: Int

    /// The index to search with: `index` while nothing was saved since it
    /// was built, else a new one.
    static func current(_ index: CatalogSearchIndex?, projects: [ToolProject], revision: Int) -> CatalogSearchIndex {
        if let index, index.revision == revision { return index }
        return CatalogSearchIndex(projects, revision: revision)
    }

    init(_ projects: [ToolProject], revision: Int = 0) {
        self.revision = revision
        rows = projects.map { p in
            (p, [p.name, p.shortDescription, p.longDescription, p.category, p.githubURL, p.websiteURL]
                .map { $0.lowercased() }
                + p.tags.map { $0.lowercased() }
                + [p.notes.lowercased(), p.personalNote.lowercased()]
                + p.useCases.map { $0.lowercased() })
        }
    }

    func matches(_ query: String) -> [ToolProject] {
        let q = query.lowercased()
        return rows.filter { row in row.fields.contains { $0.contains(q) } }.map(\.project)
    }
}
