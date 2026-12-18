import Foundation

var failures = 0
func check(_ name: String, _ ok: Bool) {
    print((ok ? "PASS: " : "FAIL: ") + name)
    if !ok { failures += 1 }
}

let a = UUID(), b = UUID(), c = UUID()
let order = [a, b, c]

var state = CatalogBatchClick.State()
state = CatalogBatchClick.apply(state, clicked: a, command: false, shift: false, orderedIDs: order)
check("plain click selects one row and clears the batch",
      state.selected == a && state.batch.isEmpty && state.anchor == a)

state = CatalogBatchClick.apply(state, clicked: b, command: true, shift: false, orderedIDs: order)
check("command-click keeps the plain-clicked row in the batch",
      state.batch == [a, b] && state.selected == a)

state = CatalogBatchClick.apply(state, clicked: b, command: true, shift: false, orderedIDs: order)
check("command-click again removes that row",
      state.batch == [a] && state.selected == a)

state = CatalogBatchClick.apply(state, clicked: c, command: false, shift: true, orderedIDs: order)
check("shift-click extends from the anchor", state.batch == [a, b, c])

state = CatalogBatchClick.apply(state, clicked: b, command: false, shift: false, orderedIDs: order)
check("a later plain click drops the batch", state.batch.isEmpty && state.selected == b)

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

// Review C (M9): only a Shift-click (without Command) reads the list order,
// so the list passes it only then; every other click gives the same state
// with an empty order.
do {
    let ids = (0..<6).map { _ in UUID() }
    let states: [CatalogBatchClick.State] = [
        .init(batch: [], anchor: nil, selected: nil),
        .init(batch: [], anchor: nil, selected: ids[1]),
        .init(batch: [ids[0], ids[2]], anchor: ids[0], selected: ids[2]),
    ]
    var same = true
    for state in states {
        for clicked in ids {
            for command in [false, true] {
                for shift in [false, true] where !(shift && !command) {
                    let full = CatalogBatchClick.apply(state, clicked: clicked, command: command, shift: shift, orderedIDs: ids)
                    let empty = CatalogBatchClick.apply(state, clicked: clicked, command: command, shift: shift, orderedIDs: [])
                    if full.batch != empty.batch || full.anchor != empty.anchor || full.selected != empty.selected { same = false }
                }
            }
        }
    }
    check("clicks other than Shift-click do not need the order", same)
    // Second look 8: and a Shift-click does get it, and uses it: the range
    // from the anchor follows the list order.
    check("the list passes the order to a Shift-click", CatalogBatchClick.needsOrder(command: false, shift: true)
          && !CatalogBatchClick.needsOrder(command: false, shift: false)
          && !CatalogBatchClick.needsOrder(command: true, shift: true)
          && !CatalogBatchClick.needsOrder(command: true, shift: false))
    let anchored = CatalogBatchClick.State(batch: [], anchor: ids[1], selected: ids[1])
    let range = CatalogBatchClick.apply(anchored, clicked: ids[4], command: false, shift: true, orderedIDs: ids)
    check("a Shift-click selects the range in list order", range.batch == Set(ids[1...4]))
    let sorted = [ids[0], ids[1], ids[5], ids[4], ids[2], ids[3]]   // the list sorted another way
    let other = CatalogBatchClick.apply(anchored, clicked: ids[4], command: false, shift: true, orderedIDs: sorted)
    check("another sort gives that sort's range", other.batch == [ids[1], ids[5], ids[4]])
}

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

// Up and Down in the list (review 18 Dec).
do {
    let r = (0..<3).map { _ in UUID() }
    check("down: the next row", CatalogBatchClick.step(from: r[0], by: 1, in: r) == r[1])
    check("up: the row before", CatalogBatchClick.step(from: r[1], by: -1, in: r) == r[0])
    check("down at the end stays", CatalogBatchClick.step(from: r[2], by: 1, in: r) == r[2])
    check("up at the top stays", CatalogBatchClick.step(from: r[0], by: -1, in: r) == r[0])
    check("nothing selected, down: the first", CatalogBatchClick.step(from: nil, by: 1, in: r) == r[0])
    check("nothing selected, up: the last", CatalogBatchClick.step(from: nil, by: -1, in: r) == r[2])
    check("a row not shown, down: the first", CatalogBatchClick.step(from: UUID(), by: 1, in: r) == r[0])
    check("empty list: nothing", CatalogBatchClick.step(from: nil, by: 1, in: []) == nil)
}

if failures > 0 { print("\(failures) failed"); exit(1) }
print("BatchClick: all passed")
