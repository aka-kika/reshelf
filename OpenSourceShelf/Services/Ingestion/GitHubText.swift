import Foundation

/// GitHub writes emoji in repo descriptions as shortcodes (":cherry_blossom:")
/// and its own site turns them into pictures; reshelf showed the raw text
/// (coordinator, 30 Nov). The descriptions are cleaned where they come in
/// (`GitHubRepoInfo.cleanDescription`, used by capture, import and refresh)
/// and where they are shown, so rows saved before this read clean too
/// without rewriting what is stored.
enum GitHubText {
    /// A shortcode: colon, letters, digits, `_`, `+` or `-` with at least one
    /// letter (or GitHub's `+1`, `-1` and its two number codes `100` and `1234`,
    /// review C, D-B5), colon, not glued to a word or another colon (keeps "10:30:00",
    /// "a:b:c" and links as they are).
    private static let shortcode = try! NSRegularExpression(
        pattern: #"(?<![\w:/]):(?:[a-z0-9_+\-]*[a-z][a-z0-9_+\-]*|[+\-]1|100|1234):(?![\w:/])"#,
        options: [.caseInsensitive])

    static func clean(_ text: String) -> String {
        guard text.contains(":") else { return text }
        let range = NSRange(text.startIndex..., in: text)
        guard shortcode.firstMatch(in: text, range: range) != nil else { return text }
        let stripped = shortcode.stringByReplacingMatches(in: text, range: range, withTemplate: "")
        return stripped
            .replacingOccurrences(of: #"[ \t]{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}
