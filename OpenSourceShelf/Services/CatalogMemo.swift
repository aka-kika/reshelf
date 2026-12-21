import Foundation

/// What the catalog looks like to a list or a count, in three numbers that
/// cost nothing to read: the save revision (every save goes through
/// `CatalogSave`), the row count (a repo added or removed shows here as soon
/// as `@Query` has the new rows), and the refresh bus's revision (a clone
/// made, removed or found on disk changes Cloned without a save).
struct CatalogStamp: Equatable {
    var saves: Int
    var rows: Int
    var refresh: UInt
}

/// The last result worked out from the catalog, and what it came from.
/// Speed fix (20 Dec): every click in the list or the sidebar sorted,
/// filtered and counted the whole shelf again (1,155 repos, 9,948 tags),
/// though a click changes none of it. A plain class kept in `@State`, so
/// filling it while drawing does not draw again; only a different key
/// works the result out anew.
final class CatalogMemo<Key: Equatable, Value> {
    private var last: (key: Key, value: Value)?
    /// How many times the result was worked out (the test counts them).
    private(set) var computeCount = 0

    func value(for key: Key, compute: () -> Value) -> Value {
        if let last, last.key == key { return last.value }
        let value = compute()
        last = (key, value)
        computeCount += 1
        return value
    }
}

/// What a panel found out about each repo, for a panel that shows one repo
/// at a time and stays open while the repo changes (speed fix 2, 20 Dec: the
/// details panel was rebuilt for every repo picked). Read with the repo on
/// screen: what was found for one repo never shows on another, even when it
/// comes back after the switch.
struct PerRepo<Value> {
    private var values: [UUID: Value] = [:]
    private let empty: Value

    init(empty: Value) {
        self.empty = empty
    }

    subscript(id: UUID) -> Value {
        get { values[id] ?? empty }
        set { values[id] = newValue }
    }

    /// On a switch: forget the repos that `keep` lets go (the panel keeps
    /// the ones with something running, and the repo now picked, so a clone
    /// that failed while she looked elsewhere still says why: review 21 Dec).
    mutating func keepOnly(where keep: (UUID, Value) -> Bool) {
        values = values.filter { keep($0.key, $0.value) }
    }

    /// How many repos it holds something for (the test reads it).
    var count: Int { values.count }
}
