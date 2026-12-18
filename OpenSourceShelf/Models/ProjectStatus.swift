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

    var sfSymbol: String {
        switch self {
        // Picked by Kika in Mocker, 18 Dec: each shelf its own sign. Not a
        // star (GitHub's star count), not books (Library), not a stack
        // (Categories), not a tag (Tags).
        case .topShelf: "heart.fill"
        case .collector: "tray.full"
        case .yardSale: "archivebox"
        }
    }
}

/// How a click changes the list's batch. A plain click is one row. The first
/// ⌘-click after that keeps the plain-clicked row in the batch, so the rows
/// that look selected are the rows a batch action (and ⌘T) will use.
enum CatalogBatchClick {
    /// Only a Shift-click without Command reads the list order; the list
    /// passes it only then (review C, M9).
    static func needsOrder(command: Bool, shift: Bool) -> Bool { shift && !command }

    struct State: Equatable {
        var batch: Set<UUID> = []
        var anchor: UUID?
        var selected: UUID?
    }

    static func apply(_ state: State, clicked: UUID, command: Bool, shift: Bool,
                      orderedIDs: [UUID]) -> State {
        var next = state
        if command {
            if next.batch.isEmpty, let current = next.selected, current != clicked {
                next.batch.insert(current)
                if next.anchor == nil { next.anchor = current }
            }
            if next.batch.contains(clicked) {
                next.batch.remove(clicked)
            } else {
                next.batch.insert(clicked)
                if next.anchor == nil { next.anchor = clicked }
            }
            return next
        }
        if shift, let anchor = next.anchor ?? next.selected,
           let from = orderedIDs.firstIndex(of: anchor),
           let to = orderedIDs.firstIndex(of: clicked) {
            next.batch.formUnion(orderedIDs[min(from, to)...max(from, to)])
            return next
        }
        next.batch.removeAll()
        next.anchor = clicked
        next.selected = clicked
        return next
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
    /// Up or Down in the list: the row before or after the selected one,
    /// stopping at the ends; with nothing selected (or a row the list no
    /// longer shows), Down starts at the top and Up at the bottom (review
    /// 18 Dec). nil when the list is empty.
    static func step(from selected: UUID?, by delta: Int, in ids: [UUID]) -> UUID? {
        guard !ids.isEmpty else { return nil }
        guard let selected, let index = ids.firstIndex(of: selected) else {
            return delta > 0 ? ids.first : ids.last
        }
        return ids[min(max(index + delta, 0), ids.count - 1)]
    }

    static func selectionAfterMove(selected: UUID?, before: [UUID], after: [UUID]) -> UUID? {
        guard let selected else { return nil }
        if after.contains(selected) { return selected }
        let shown = Set(after)
        guard let index = before.firstIndex(of: selected) else { return after.first }
        if let next = before[(index + 1)...].first(where: shown.contains) { return next }
        return before[..<index].last(where: shown.contains)
    }
}
