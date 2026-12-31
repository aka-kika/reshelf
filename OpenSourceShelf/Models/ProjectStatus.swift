import Foundation

/// Where a tool sits on your shelf. New captures land in `.collector` by default;
/// you optionally promote keepers to `.topShelf` or let duds go to `.yardSale`.
enum ProjectStatus: String, CaseIterable, Codable {
    case topShelf = "topShelf"     // the keepers / favorites
    case collector = "collector"   // your collection — default home for new captures
    case yardSale = "yardSale"     // letting it go / archived

    /// Where freshly captured repos start.
    static let defaultStatus: ProjectStatus = .collector

    var displayName: String {
        switch self {
        case .topShelf: "Top Shelf"
        case .collector: "The Collector"
        case .yardSale: "Yard Sale"
        }
    }

    /// The Collector's icon, our own drawing (an asset, not an SF Symbol;
    /// `FindsJarIcon` draws it).
    static let findsJarAsset = "FindsJar"

    /// An SF Symbol's name, or `findsJarAsset`.
    var iconName: String {
        switch self {
        // The star in sage and a wave goodbye (Mocker, round 2, 21 Dec). The
        // Collector is a jar of finds, drawn for reshelf: Kika's pick over
        // Apple's symbols (31 Dec; it was a tray, then a cabinet). Not books
        // (Library), not a stack (Categories), not a tag (Tags). GitHub's star
        // count is a gray star in text, the shelf's a filled sage one.
        case .topShelf: "star.fill"
        case .collector: Self.findsJarAsset
        case .yardSale: "hand.wave"
        }
    }
}

/// The list's two selections and the table's one. The table highlights a set
/// of rows; the inspector shows one of them (`selected`), and two or more are
/// the batch a batch action (and ⌘T) uses. ⌘-click and ⇧-click are the
/// table's own (21 Dec: the list became a table).
enum CatalogBatchClick {
    /// The rows the table highlights: the batch, else the inspector's row.
    static func highlighted(batch: Set<UUID>, selected: UUID?) -> Set<UUID> {
        guard batch.isEmpty else { return batch }
        return selected.map { [$0] } ?? []
    }

    /// The table's new selection, split into the batch and the inspector's
    /// row. One row: that row, no batch. Several: the batch, and the
    /// inspector keeps its row while it is one of them, so building a batch
    /// never costs the detail view; else it takes the row just added (the
    /// first in list order). None (a click on empty space): the inspector
    /// keeps its row.
    static func fromTable(_ rows: Set<UUID>, batch: Set<UUID>, selected: UUID?,
                          orderedIDs: [UUID]) -> (batch: Set<UUID>, selected: UUID?) {
        if rows.isEmpty { return ([], selected) }
        if rows.count == 1 { return ([], rows.first) }
        if let selected, rows.contains(selected) { return (rows, selected) }
        let added = rows.subtracting(highlighted(batch: batch, selected: selected))
        let pool = added.isEmpty ? rows : added
        return (rows, orderedIDs.first(where: pool.contains) ?? pool.first)
    }

    /// The rows ⌘T / ⌘Y / ⌘⇧G move: the batch rows the list shows (a filter
    /// can hide some), in list order, even a batch of one. With no visible
    /// batch, the row the inspector shows.
    static func shelfMoveTargets(batch: Set<UUID>, selected: UUID?, visibleIDs: [UUID]) -> [UUID] {
        let visibleBatch = visibleIDs.filter(batch.contains)
        if !visibleBatch.isEmpty { return visibleBatch }
        guard let selected, visibleIDs.contains(selected) || batch.isEmpty else { return [] }
        return [selected]
    }

    /// The row to select after a shelf move: the same one while the list still
    /// shows it, else the row that took its place (the next one, or the one
    /// before when it was last), so ⌘Y can go on down the list instead of
    /// moving the hidden repo again (review 18 Dec). nil when the list is empty.
    static func selectionAfterMove(selected: UUID?, before: [UUID], after: [UUID]) -> UUID? {
        guard let selected else { return nil }
        if after.contains(selected) { return selected }
        let shown = Set(after)
        guard let index = before.firstIndex(of: selected) else { return after.first }
        if let next = before[(index + 1)...].first(where: shown.contains) { return next }
        return before[..<index].last(where: shown.contains)
    }
}
