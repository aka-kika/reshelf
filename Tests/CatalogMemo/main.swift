import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String) {
    if !ok { failures += 1; print("FAIL: \(what)") }
}

struct Key: Equatable {
    var stamp: CatalogStamp
    var sidebar: String
}

let memo = CatalogMemo<Key, [Int]>()
var runs = 0
func list(_ key: Key) -> [Int] {
    memo.value(for: key) { runs += 1; return [key.stamp.saves, key.stamp.rows] }
}

let start = Key(stamp: CatalogStamp(saves: 3, rows: 1155, refresh: 0), sidebar: "all")
check(list(start) == [3, 1155], "first look works the list out")
// A click, Up or Down, a batch pick: the same key, so the same list.
for _ in 0..<50 { _ = list(start) }
check(runs == 1 && memo.computeCount == 1, "fifty clicks reuse the list (worked out \(runs) times)")

// Each thing the list comes from makes it new once.
var key = start
key.stamp.saves = 4      // a shelf move, a tag, a note
check(list(key) == [4, 1155] && runs == 2, "a save works it out again")
_ = list(key)
check(runs == 2, "and keeps it after")
key.stamp.rows = 1154    // a repo removed
check(list(key) == [4, 1154] && runs == 3, "a repo removed works it out again")
key.stamp.refresh = 1    // a clone made or removed
_ = list(key)
check(runs == 4, "a clone change works it out again")
key.sidebar = "topShelf" // another sidebar row
_ = list(key)
check(runs == 5, "another sidebar row works it out again")

// Back to an earlier key: only the last one is kept, so it is worked out again
// (never an old list for a newer catalog).
_ = list(start)
check(runs == 6, "an earlier key is not served from an older list")

check(CatalogStamp(saves: 1, rows: 2, refresh: 3) == CatalogStamp(saves: 1, rows: 2, refresh: 3),
      "same stamp is equal")
check(CatalogStamp(saves: 1, rows: 2, refresh: 3) != CatalogStamp(saves: 1, rows: 2, refresh: 4),
      "refresh counts in the stamp")

// Speed fix 2: one details panel for every repo. What it finds is kept per
// repo, so nothing found for one repo shows on another.
struct Found {
    var info: String?
    var busy = false
}
var panel = PerRepo(empty: Found())
let repoA = UUID(), repoB = UUID()
panel[repoA].info = "A's GitHub info"
check(panel[repoA].info == "A's GitHub info", "A shows its own info")
check(panel[repoB].info == nil, "B, picked next, does not show A's info")

// A switch to B while a pull runs for A: A's entry stays (busy), B starts empty.
panel[repoA].busy = true
panel.keepOnly { id, found in found.busy || id == repoB }
check(panel.count == 1 && panel[repoB].info == nil, "a switch keeps only repos with work running")
// The pull for A finishes after the switch: it lands on A, never on B.
panel[repoA].busy = false
panel[repoA].info = "A pulled"
check(panel[repoB].info == nil && !panel[repoB].busy, "a late answer for A does not show on B")
check(panel[repoA].info == "A pulled", "and A has it when picked again")
// Back to A after its pull ended with a message: A keeps it (review 21 Dec).
panel[repoA].info = "A could not pull"
panel.keepOnly { id, found in found.busy || id == repoA }
check(panel[repoA].info == "A could not pull", "the repo picked again keeps what came back for it")
// On to B: A goes (nothing runs), so A opens fresh next time, as before.
panel.keepOnly { id, found in found.busy || id == repoB }
check(panel[repoA].info == nil, "an idle repo left behind opens fresh next time")

if failures == 0 { print("CatalogMemo: all passed") } else { exit(1) }
