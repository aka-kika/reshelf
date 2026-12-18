import Foundation

/// How the catalog list is ordered: what to sort by and which way (Kika, 18 Dec:
/// "There is no way to change direction"). One global setting, kept in
/// UserDefaults, the same on every shelf, folder, tag and category. Fits lists
/// keep their own sort (`CatalogSortOrder`, Best Fit first) and are not touched.
struct CatalogSort: Equatable {
    var field: Field
    var direction: Direction

    static let standard = CatalogSort(field: .added, direction: .standard)

    enum Field: String, CaseIterable, Identifiable {
        case added, updated, name, stars
        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .added: "Recently Added"
            case .updated: "Recently Updated"
            case .name: "Name"
            case .stars: "Stars"
            }
        }

        /// The same icons the menu had before.
        var icon: String {
            switch self {
            case .added: "clock"
            case .updated: "arrow.trianglehead.2.clockwise"
            case .name: "textformat"
            case .stars: "star"
            }
        }

        /// The direction's words, which follow what is sorted.
        func label(_ direction: Direction) -> String {
            switch (self, direction) {
            case (.added, .standard), (.updated, .standard): "Newest First"
            case (.added, .reversed), (.updated, .reversed): "Oldest First"
            case (.name, .standard): "A to Z"
            case (.name, .reversed): "Z to A"
            case (.stars, .standard): "Most First"
            case (.stars, .reversed): "Fewest First"
            }
        }
    }

    /// `standard` is each field's usual way (newest, A to Z, most stars);
    /// `reversed` the other way. It stays when the field changes, as in Mail.
    enum Direction: String, CaseIterable, Identifiable {
        case standard, reversed
        var id: String { rawValue }
    }

    /// "Recently Added, Newest First": the Sort button's help and VoiceOver label.
    var summary: String { "\(field.displayName), \(field.label(direction))" }

    // MARK: Saved setting

    static let fieldKey = "reshelf.catalogSort.field"
    static let directionKey = "reshelf.catalogSort.direction"
    /// The one setting before 18 Dec ("recentlyAdded", "lastUpdated", "name", "stars").
    static let legacyKey = "reshelf.catalogSortOrder"

    /// Once, on the first launch with sort direction: the old choice becomes a
    /// field with its usual direction; an unknown or missing one becomes
    /// Recently Added, Newest First. The old key stays for older builds.
    static func migrateIfNeeded(_ defaults: UserDefaults = .standard) {
        guard defaults.object(forKey: fieldKey) == nil else { return }
        let field: Field
        switch defaults.string(forKey: legacyKey) {
        case "lastUpdated": field = .updated
        case "name": field = .name
        case "stars": field = .stars
        default: field = .added
        }
        defaults.set(field.rawValue, forKey: fieldKey)
        defaults.set(Direction.standard.rawValue, forKey: directionKey)
    }

    // MARK: Ordering

    /// One row's sort values, read once (SwiftData getters are slow and star
    /// strings would be parsed on every comparison).
    struct Key {
        var name: String
        var added: Date
        var updated: Date?
        /// From `starValue`: -1 when the count is unknown.
        var stars: Double
        /// The last tie-breaker, so two rows of the same name keep their places.
        var link: String
    }

    /// The chosen field first, then Recently Updated newest first, then Name
    /// A to Z (Kika: many repos have 0 stars). Rows with no update date or no
    /// star count go last whichever the direction, rather than passing for the
    /// oldest or the fewest.
    func ordered<T>(_ items: [T], key: (T) -> Key) -> [T] {
        let keyed = items.map { (key($0), $0) }
        return keyed.sorted { comesBefore($0.0, $1.0) }.map(\.1)
    }

    func comesBefore(_ a: Key, _ b: Key) -> Bool {
        let flip = direction == .reversed
        switch field {
        case .added:
            if a.added != b.added { return flip ? a.added < b.added : a.added > b.added }
        case .updated:
            switch (a.updated, b.updated) {
            case let (l?, r?) where l != r: return flip ? l < r : l > r
            case (_?, nil): return true
            case (nil, _?): return false
            default: break
            }
        case .name:
            let order = a.name.localizedCaseInsensitiveCompare(b.name)
            if order != .orderedSame { return flip ? order == .orderedDescending : order == .orderedAscending }
        case .stars:
            let known = (a.stars >= 0, b.stars >= 0)
            if known == (true, false) { return true }
            if known == (false, true) { return false }
            if a.stars != b.stars { return flip ? a.stars < b.stars : a.stars > b.stars }
        }
        return Self.tieBreak(a, b)
    }

    /// Recently Updated newest first (no date last), then Name A to Z, then the link.
    static func tieBreak(_ a: Key, _ b: Key) -> Bool {
        switch (a.updated, b.updated) {
        case let (l?, r?) where l != r: return l > r
        case (_?, nil): return true
        case (nil, _?): return false
        default: break
        }
        let order = a.name.localizedCaseInsensitiveCompare(b.name)
        if order != .orderedSame { return order == .orderedAscending }
        return a.link < b.link
    }
}
