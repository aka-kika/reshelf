import Foundation

var failures = 0
func check(_ name: String, _ ok: Bool, _ got: Any = "") {
    print((ok ? "PASS: " : "FAIL: ") + name + (ok ? "" : "  got \(got)"))
    if !ok { failures += 1 }
}

// Labels and the button's words.
let labels = CatalogSort.Field.allCases.map { f in CatalogSort.Direction.allCases.map { f.label($0) } }
check("direction words", labels == [["Newest First", "Oldest First"], ["Newest First", "Oldest First"],
                                    ["A to Z", "Z to A"], ["Most First", "Fewest First"]], labels)
check("field names", CatalogSort.Field.allCases.map(\.displayName)
      == ["Recently Added", "Recently Updated", "Name", "Stars"])
check("summary", CatalogSort(field: .added, direction: .standard).summary == "Recently Added, Newest First")
check("summary reversed", CatalogSort(field: .stars, direction: .reversed).summary == "Stars, Fewest First")

// Ordering.
func day(_ n: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(n) * 86_400) }
typealias K = CatalogSort.Key
let rows: [K] = [
    K(name: "beta",  added: day(3), updated: day(10), stars: 0,   link: "b"),
    K(name: "Alpha", added: day(1), updated: day(20), stars: 0,   link: "a"),
    K(name: "gamma", added: day(2), updated: nil,     stars: 500, link: "g"),
    K(name: "delta", added: day(4), updated: day(5),  stars: -1,  link: "d"),
    K(name: "Epsilon", added: day(1), updated: day(20), stars: 0, link: "e"),
]
func names(_ sort: CatalogSort) -> [String] { sort.ordered(rows) { $0 }.map(\.name) }

check("added newest", names(.init(field: .added, direction: .standard)) == ["delta", "beta", "gamma", "Alpha", "Epsilon"],
      names(.init(field: .added, direction: .standard)))
check("added oldest (same day: updated, then name)", names(.init(field: .added, direction: .reversed))
      == ["Alpha", "Epsilon", "gamma", "beta", "delta"], names(.init(field: .added, direction: .reversed)))
check("updated newest, no date last", names(.init(field: .updated, direction: .standard))
      == ["Alpha", "Epsilon", "beta", "delta", "gamma"], names(.init(field: .updated, direction: .standard)))
check("updated oldest, no date still last", names(.init(field: .updated, direction: .reversed))
      == ["delta", "beta", "Alpha", "Epsilon", "gamma"], names(.init(field: .updated, direction: .reversed)))
check("name A to Z, case ignored", names(.init(field: .name, direction: .standard))
      == ["Alpha", "beta", "delta", "Epsilon", "gamma"], names(.init(field: .name, direction: .standard)))
check("name Z to A", names(.init(field: .name, direction: .reversed))
      == ["gamma", "Epsilon", "delta", "beta", "Alpha"], names(.init(field: .name, direction: .reversed)))
// Stars: the zeros keep Recently Updated newest first, then name; unknown last.
check("stars most first", names(.init(field: .stars, direction: .standard))
      == ["gamma", "Alpha", "Epsilon", "beta", "delta"], names(.init(field: .stars, direction: .standard)))
check("stars fewest first, unknown still last", names(.init(field: .stars, direction: .reversed))
      == ["Alpha", "Epsilon", "beta", "gamma", "delta"], names(.init(field: .stars, direction: .reversed)))
// Same name, same everything: the link decides, so the order never flips.
let twins = [K(name: "same", added: day(1), updated: nil, stars: 0, link: "z"),
             K(name: "same", added: day(1), updated: nil, stars: 0, link: "a")]
check("twins keep one order", CatalogSort.standard.ordered(twins) { $0 }.map(\.link) == ["a", "z"])
check("twins, input reversed", CatalogSort.standard.ordered(twins.reversed()) { $0 }.map(\.link) == ["a", "z"])

// The one-time move of the old setting.
func migrated(_ old: String?) -> (String?, String?) {
    let suite = "reshelf.test.catalogSort.\(UUID().uuidString)"
    let d = UserDefaults(suiteName: suite)!
    if let old { d.set(old, forKey: CatalogSort.legacyKey) }
    CatalogSort.migrateIfNeeded(d)
    defer { d.removePersistentDomain(forName: suite) }
    return (d.string(forKey: CatalogSort.fieldKey), d.string(forKey: CatalogSort.directionKey))
}
for (old, want) in [("recentlyAdded", "added"), ("lastUpdated", "updated"), ("name", "name"),
                    ("stars", "stars"), ("bestFit", "added"), ("something", "added")] {
    let got = migrated(old)
    check("old \(old) becomes \(want), standard", got.0 == want && got.1 == "standard", got)
}
let none = migrated(nil)
check("nothing saved: Recently Added, Newest First", none.0 == "added" && none.1 == "standard", none)
// A new setting is never overwritten.
let suite = "reshelf.test.catalogSort.kept"
let d = UserDefaults(suiteName: suite)!
d.set("stars", forKey: CatalogSort.legacyKey)
d.set("name", forKey: CatalogSort.fieldKey)
d.set("reversed", forKey: CatalogSort.directionKey)
CatalogSort.migrateIfNeeded(d)
check("runs once", d.string(forKey: CatalogSort.fieldKey) == "name" && d.string(forKey: CatalogSort.directionKey) == "reversed")
d.removePersistentDomain(forName: suite)

exit(failures == 0 ? 0 : 1)
