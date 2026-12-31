import Foundation

// The list's note mark and the folded section's read `whySaved`.
var failures = 0
func check(_ name: String, _ ok: Bool) {
    print(ok ? "ok   \(name)" : "FAIL \(name)")
    if !ok { failures += 1 }
}

let repo = ToolProject(name: "Blink")
check("no note", repo.whySaved.isEmpty)
repo.personalNote = "\n"
check("a line break left after erasing is no note", repo.whySaved.isEmpty)
repo.personalNote = " \n\t \r\n"
check("spaces and line breaks are no note", repo.whySaved.isEmpty)
repo.personalNote = "for the menu bar\n"
check("the words stay, the last line break goes", repo.whySaved == "for the menu bar")
repo.personalNote = "\nfirst line\n\nsecond line "
check("line breaks inside a note stay", repo.whySaved == "first line\n\nsecond line")
exit(failures == 0 ? 0 : 1)
