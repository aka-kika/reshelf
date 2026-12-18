import Foundation

var failures = 0
func check(_ name: String, _ ok: Bool) {
    print((ok ? "PASS: " : "FAIL: ") + name)
    if !ok { failures += 1 }
}
func link(_ text: String) -> AddLink? { URL(string: text).flatMap(AddLink.parse) }

// The plain link works as before: no note.
check("plain link", link("reshelf://add?url=https://github.com/owner/repo")
      == AddLink(url: "https://github.com/owner/repo", note: nil))
// A note, URL-encoded, with spaces and a line break.
check("note read", link("reshelf://add?url=https://github.com/owner/repo&note=Ideas%20for%20Localpen%3A%0Afour%20things")
      == AddLink(url: "https://github.com/owner/repo", note: "Ideas for Localpen:\nfour things"))
// Order does not matter; an empty or blank note is no note.
check("note first", link("reshelf://add?note=why&url=https://github.com/owner/repo")?.note == "why")
check("empty note", link("reshelf://add?url=https://github.com/owner/repo&note=")?.note == nil)
check("blank note", link("reshelf://add?url=https://github.com/owner/repo&note=%20%20")?.note == nil)
check("note trimmed", link("reshelf://add?url=https://github.com/owner/repo&note=%20why%20")?.note == "why")
// Not an add link, or no repo: nothing.
check("other host", link("reshelf://open?url=https://github.com/owner/repo") == nil)
check("other scheme", link("https://add?url=https://github.com/owner/repo") == nil)
check("no url", link("reshelf://add?note=only%20a%20note") == nil)
check("upper-case scheme", link("RESHELF://ADD?url=https://github.com/owner/repo")?.url == "https://github.com/owner/repo")

// Adding to the note that is there.
check("empty note takes it", AddLink.noteAdding("new idea", to: "") == "new idea")
check("blank note takes it", AddLink.noteAdding("new idea", to: "  \n") == "new idea")
check("added below hers", AddLink.noteAdding("new idea", to: "my words") == "my words\n\nnew idea")
check("same note twice: unchanged", AddLink.noteAdding("my words", to: "my words") == "my words")
check("already inside: unchanged", AddLink.noteAdding("idea", to: "my words\n\nidea") == "my words\n\nidea")
check("her trailing space dropped before adding", AddLink.noteAdding("b", to: "a \n") == "a\n\nb")

exit(failures == 0 ? 0 : 1)
