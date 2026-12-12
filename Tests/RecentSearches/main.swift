import Foundation
var failures = 0
func check(_ name: String, _ ok: Bool) { print((ok ? "PASS: " : "FAIL: ") + name); if !ok { failures += 1 } }
let d = UserDefaults(suiteName: "reshelf-test-recents-\(UUID().uuidString)")!
RecentSearches.add("markdown", to: d)
RecentSearches.add("swiftui chart", to: d)
RecentSearches.add("Markdown", to: d)
check("newest first, a repeat moves to the top", RecentSearches.load(d) == ["Markdown", "swiftui chart"])
RecentSearches.add("   ", to: d)
check("blank is not saved", RecentSearches.load(d).count == 2)
for i in 0..<12 { RecentSearches.add("term \(i)", to: d) }
check("at most \(RecentSearches.limit)", RecentSearches.load(d).count == RecentSearches.limit && RecentSearches.load(d).first == "term 11")
RecentSearches.add("https://example.com/?token=abc", to: d)
RecentSearches.add(String(repeating: "x", count: 81), to: d)
check("links and long texts are not kept", !RecentSearches.load(d).contains { $0.contains("://") || $0.count > 80 })
d.set(["a", "A", "https://x.y", "b"], forKey: RecentSearches.key)
check("read with the same rules", RecentSearches.load(d) == ["a", "b"])
RecentSearches.clear(d)
check("Clear forgets them", RecentSearches.load(d).isEmpty)
exit(failures == 0 ? 0 : 1)
