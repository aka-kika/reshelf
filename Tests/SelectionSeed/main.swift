import Foundation

var failed = false
func check(_ ok: Bool, _ what: String) { if !ok { print("FAIL: \(what)"); failed = true } }

let first = UUID(), third = UUID()
// Third row selected, then deleted: the first row is the same, the selection empties.
let before = SelectionSeed(firstVisibleID: first, isEmpty: false)
let after = SelectionSeed(firstVisibleID: first, isEmpty: true)
check(before != after, "emptying the selection changes the task id although the first row is the same")
check(SelectionSeed.seed(current: nil, firstVisibleID: first) == first, "an empty selection takes the first row")
check(SelectionSeed.seed(current: .project(third), firstVisibleID: first) == nil, "a selection is never replaced")
check(SelectionSeed.seed(current: nil, firstVisibleID: nil) == nil, "an empty list selects nothing")
if failed { exit(1) }
print("SelectionSeed: all passed")
