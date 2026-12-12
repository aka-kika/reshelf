import Foundation

var failed = 0
func check(_ input: String, _ want: String) {
    let got = GitHubText.clean(input)
    if got != want { print("FAIL: \(input.debugDescription) -> \(got.debugDescription), want \(want.debugDescription)"); failed += 1 }
}
check(":cherry_blossom: A command-line fuzzy finder", "A command-line fuzzy finder")
check("Fast :zap: and small :+1:", "Fast and small")
check("Done :white_check_mark:", "Done")
check("Meet at 10:30:00 today", "Meet at 10:30:00 today")
check("See https://example.com:8080/a:b: now", "See https://example.com:8080/a:b: now")
check("ratio 1:2:3", "ratio 1:2:3")
check("key:value:pair", "key:value:pair")
check("No shortcodes here.", "No shortcodes here.")
check("", "")
check(":rocket:", "")
// GitHub's number codes (review C, D-B5); other numbers stay text.
check("Fast :100: and sorted :1234:", "Fast and sorted")
check("port :8080: open", "port :8080: open")
check("score 3:100:2", "score 3:100:2")
if failed == 0 { print("GitHubShortcodes: all passed") } else { exit(1) }
