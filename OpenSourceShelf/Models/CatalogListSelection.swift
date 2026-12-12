import Foundation

/// Single list selection in the catalog.
enum CatalogListSelection: Equatable {
    case project(UUID)

    var projectID: UUID? {
        if case let .project(id) = self { return id }
        return nil
    }
}

/// When the list selects its first visible row by itself: only when nothing is
/// selected. The task's id changes when either part does.
struct SelectionSeed: Hashable {
    let firstVisibleID: UUID?
    let isEmpty: Bool

    static func seed(current: CatalogListSelection?, firstVisibleID: UUID?) -> UUID? {
        current == nil ? firstVisibleID : nil
    }
}
