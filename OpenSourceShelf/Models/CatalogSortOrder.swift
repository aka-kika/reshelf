import Foundation

/// How a fits list is ordered (Best Fit first). The catalog list uses
/// `CatalogSort` (a field and a direction) since 18 Dec; this stays as it was
/// for fits. Persisted via `@AppStorage`.
enum CatalogSortOrder: String, CaseIterable, Identifiable {
    /// Fits lists only: the order the run saved, best fit first.
    case bestFit
    case recentlyAdded
    case lastUpdated
    case name
    case stars

    var id: String { rawValue }

    /// A fits list's Sort menu: Best Fit, then these.
    static let catalogChoices: [CatalogSortOrder] = [.recentlyAdded, .lastUpdated, .name, .stars]
    static let fitsChoices: [CatalogSortOrder] = [.bestFit] + catalogChoices

    var displayName: String {
        switch self {
        case .bestFit: "Best Fit"
        case .recentlyAdded: "Recently Added"
        case .lastUpdated: "Recently Updated"
        case .name: "Name (A–Z)"
        case .stars: "Most Stars"
        }
    }

    var icon: String {
        switch self {
        case .bestFit: "line.3.horizontal.decrease"
        case .recentlyAdded: "clock"
        case .lastUpdated: "arrow.trianglehead.2.clockwise"
        case .name: "textformat"
        case .stars: "star"
        }
    }

    func sorted(_ projects: [ToolProject]) -> [ToolProject] {
        // Read each sort key once per project, then sort the plain values.
        // SwiftData attribute getters are slow, and the star string would
        // otherwise be re-parsed on every comparison (~20k times at 950 repos).
        let keys: [SortKey] = projects.map { project in
            SortKey(
                project: project,
                name: project.name,
                added: project.addedDate,
                updated: self == .lastUpdated ? project.lastUpdatedDate : nil,
                stars: self == .stars ? Self.starValue(project.stars) : 0
            )
        }
        let ordered: [SortKey]
        switch self {
        case .bestFit:
            ordered = keys
        case .recentlyAdded:
            ordered = keys.sorted { $0.added > $1.added }
        case .lastUpdated:
            // Newest upstream activity first. Rows with no date yet (never
            // captured with it, never refreshed) sink to the bottom rather than
            // pretending to be ancient, and tie-break by name so the order is stable.
            ordered = keys.sorted { a, b in
                switch (a.updated, b.updated) {
                case let (l?, r?):
                    return l == r ? a.nameOrderedBefore(b) : l > r
                case (nil, nil):
                    return a.nameOrderedBefore(b)
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                }
            }
        case .name:
            ordered = keys.sorted { $0.nameOrderedBefore($1) }
        case .stars:
            // Ties (and blanks) fall back to name so order stays stable.
            ordered = keys.sorted { a, b in
                a.stars == b.stars ? a.nameOrderedBefore(b) : a.stars > b.stars
            }
        }
        return ordered.map(\.project)
    }

    private struct SortKey {
        let project: ToolProject
        let name: String
        let added: Date
        let updated: Date?
        let stars: Double

        func nameOrderedBefore(_ other: SortKey) -> Bool {
            name.localizedCaseInsensitiveCompare(other.name) == .orderedAscending
        }
    }

    /// Parse a GitHub-style star string ("18.2k", "1.5M", "342", "1,024") into a
    /// number for sorting. Blank/unparseable values sort last (-1).
    static func starValue(_ raw: String) -> Double {
        var s = raw.trimmingCharacters(in: .whitespaces).lowercased()
        guard !s.isEmpty else { return -1 }
        var multiplier = 1.0
        if s.hasSuffix("k") { multiplier = 1_000; s.removeLast() }
        else if s.hasSuffix("m") { multiplier = 1_000_000; s.removeLast() }
        s = s.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)
        guard let value = Double(s) else { return -1 }
        return value * multiplier
    }
}

extension CatalogSort {
    func sorted(_ projects: [ToolProject]) -> [ToolProject] {
        ordered(projects) { project in
            Key(name: project.name, added: project.addedDate, updated: project.lastUpdatedDate,
                stars: field == .stars ? CatalogSortOrder.starValue(project.stars) : 0,
                link: project.githubURL.lowercased())
        }
    }
}
