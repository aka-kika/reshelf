import Foundation

/// Her last searches in the search panel, newest first. Kept in this Mac's
/// app preferences (UserDefaults, key `reshelf.recentSearches`): not in the
/// catalog, its backups or exports, never synced by reshelf (a Time Machine
/// backup of the Mac carries the preferences file, as for any app). Links and
/// long texts are never kept (review O7).
enum RecentSearches {
    static let key = "reshelf.recentSearches"
    static let limit = 8

    static let longest = 80

    /// What is kept: a plain search, not a link and not a pasted text.
    static func isKeepable(_ text: String) -> Bool {
        !text.isEmpty && text.count <= longest && !text.contains("://") && !text.contains(where: \.isNewline)
    }

    /// Read with the same rules it is written with (review DeepSeek 40).
    static func load(_ defaults: UserDefaults = .standard) -> [String] {
        var seen: [String] = []
        for item in defaults.stringArray(forKey: key) ?? [] where isKeepable(item)
            && !seen.contains(where: { $0.caseInsensitiveCompare(item) == .orderedSame }) {
            seen.append(item)
        }
        return Array(seen.prefix(limit))
    }

    /// Newest first, no repeats (any case), at most `limit`.
    static func add(_ text: String, to defaults: UserDefaults = .standard) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isKeepable(clean) else { return }
        var list = load(defaults).filter { $0.caseInsensitiveCompare(clean) != .orderedSame }
        list.insert(clean, at: 0)
        defaults.set(Array(list.prefix(limit)), forKey: key)
    }

    static func clear(_ defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }
}
