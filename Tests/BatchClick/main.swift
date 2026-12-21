import Foundation

var failures = 0
func check(_ name: String, _ ok: Bool) {
    print((ok ? "PASS: " : "FAIL: ") + name)
    if !ok { failures += 1 }
}

let a = UUID(), b = UUID(), c = UUID()
let order = [a, b, c]

// The table's selection (21 Dec: the list became a table).
check("one picked row is the inspector's, no batch",
      CatalogBatchClick.fromTable([a], batch: [], selected: nil, orderedIDs: order) == ([], a))
do {
    let two = CatalogBatchClick.fromTable([a, b], batch: [], selected: a, orderedIDs: order)
    check("a command-click makes a batch and the inspector keeps its row",
          two.batch == [a, b] && two.selected == a)
    let back = CatalogBatchClick.fromTable([b], batch: [a, b], selected: a, orderedIDs: order)
    check("down to one row: that row, no batch", back.batch.isEmpty && back.selected == b)
    let dropped = CatalogBatchClick.fromTable([b, c], batch: [a, b], selected: a, orderedIDs: order)
    check("the inspector's row left the batch: it takes the row just added",
          dropped.batch == [b, c] && dropped.selected == c)
    let jumped = CatalogBatchClick.fromTable([b, c], batch: [], selected: a, orderedIDs: order)
    check("a range without the inspector's row: the first in list order",
          jumped.batch == [b, c] && jumped.selected == b)
    let empty = CatalogBatchClick.fromTable([], batch: [a, b], selected: a, orderedIDs: order)
    check("a click on empty space drops the batch, the inspector keeps its row",
          empty.batch.isEmpty && empty.selected == a)
}
check("the table highlights the batch", CatalogBatchClick.highlighted(batch: [a, c], selected: b) == [a, c])
check("with no batch, the inspector's row", CatalogBatchClick.highlighted(batch: [], selected: b) == [b])
check("nothing picked: nothing lit", CatalogBatchClick.highlighted(batch: [], selected: nil).isEmpty)

// ⌘T targets (71cf): visible batch rows only, a batch of one included.
check("command-T moves the visible batch rows, in list order",
      CatalogBatchClick.shelfMoveTargets(batch: [c, a], selected: b, visibleIDs: order) == [a, c])
check("command-T skips batch rows a filter hides",
      CatalogBatchClick.shelfMoveTargets(batch: [a, c], selected: a, visibleIDs: [a, b]) == [a])
check("a batch of one moves that row, not the inspector row",
      CatalogBatchClick.shelfMoveTargets(batch: [b], selected: a, visibleIDs: order) == [b])
check("no batch moves the inspector row",
      CatalogBatchClick.shelfMoveTargets(batch: [], selected: b, visibleIDs: [a]) == [b])
check("a batch the filter hides falls back to a visible inspector row",
      CatalogBatchClick.shelfMoveTargets(batch: [c], selected: a, visibleIDs: [a, b]) == [a])
check("a hidden batch and a hidden inspector row move nothing",
      CatalogBatchClick.shelfMoveTargets(batch: [c], selected: c, visibleIDs: [a, b]).isEmpty)

// After a shelf move (review 18 Dec): the row that took the moved one's place.
do {
    let r = (0..<5).map { _ in UUID() }
    check("still shown: stays", CatalogBatchClick.selectionAfterMove(selected: r[2], before: r, after: r) == r[2])
    check("moved off: the next row",
          CatalogBatchClick.selectionAfterMove(selected: r[2], before: r, after: [r[0], r[1], r[3], r[4]]) == r[3])
    check("last row moved off: the one before",
          CatalogBatchClick.selectionAfterMove(selected: r[4], before: r, after: Array(r[0..<4])) == r[3])
    check("a batch took the next rows too: the first one still shown after",
          CatalogBatchClick.selectionAfterMove(selected: r[1], before: r, after: [r[0], r[4]]) == r[4])
    check("list emptied: nothing", CatalogBatchClick.selectionAfterMove(selected: r[0], before: [r[0]], after: []) == nil)
    check("nothing selected: nothing", CatalogBatchClick.selectionAfterMove(selected: nil, before: r, after: r) == nil)
}

if failures > 0 { print("\(failures) failed"); exit(1) }
print("BatchClick: all passed")
