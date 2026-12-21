import Foundation

/// Picking more than one tag (Kika, 21 Dec): after a tag, the bar under the
/// list title offers the tags most common among the repos shown; each one
/// picked keeps only the repos that also have it; Reset clears them all.
/// Tags in the details panel can be added and removed by hand. Tags compare
/// by `SidebarTagKey`, so "menu-bar" and "menubar" are one tag.
enum TagNarrowing {
    /// One tag: its key, and the spelling shown.
    struct Tag: Hashable {
        let key: String
        let name: String
    }

    /// A tag the bar offers, and how many of the shown repos have it.
    struct Suggestion: Hashable {
        let tag: Tag
        let count: Int
    }

    /// Whether a repo with `tags` has every picked key.
    static func keeps(_ tags: [String], picked: [String]) -> Bool {
        guard !picked.isEmpty else { return true }
        let keys = Set(tags.map { SidebarTagKey.key(for: $0) })
        return picked.allSatisfy(keys.contains)
    }

    /// The tags most common among the repos shown (`repoTags`, one list per
    /// repo) that are not picked yet and would narrow the list: a tag every
    /// shown repo has narrows nothing. Most repos first, then by name; each
    /// in its most used spelling.
    static func suggestions(_ repoTags: [[String]], picked: [String], limit: Int = 8,
                            isUseful: (String) -> Bool = { _ in true }) -> [Suggestion] {
        let pickedKeys = Set(picked)
        var counts: [String: Int] = [:]
        var spellings: [String: [String: Int]] = [:]
        for tags in repoTags {
            var seen = Set<String>()
            for raw in tags {
                let name = raw.trimmingCharacters(in: .whitespaces).lowercased()
                guard !name.isEmpty, isUseful(name) else { continue }
                let key = SidebarTagKey.key(for: name)
                guard !key.isEmpty, !pickedKeys.contains(key) else { continue }
                spellings[key, default: [:]][name, default: 0] += 1
                if seen.insert(key).inserted { counts[key, default: 0] += 1 }
            }
        }
        let shown = repoTags.count
        return counts.filter { $0.value < shown }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(limit)
            .map { key, count in
                let name = spellings[key]?.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? key
                return Suggestion(tag: Tag(key: key, name: name), count: count)
            }
    }

    /// Tags typed in the details panel, written the way GitHub writes topics
    /// (lower case, a space becomes a hyphen; a comma starts another tag),
    /// added after the repo's own. Nil when nothing new is left.
    static func adding(_ raw: String, to tags: [String]) -> [String]? {
        var result = tags
        var keys = Set(tags.map { SidebarTagKey.key(for: $0) })
        for piece in raw.split(separator: ",") {
            let cleaned = piece.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                .split(whereSeparator: \.isWhitespace).joined(separator: "-")
            let key = SidebarTagKey.key(for: cleaned)
            guard !key.isEmpty, keys.insert(key).inserted else { continue }
            result.append(cleaned)
        }
        return result.count > tags.count ? result : nil
    }

    /// The repo's tags without one: every spelling of its key goes.
    static func removing(_ tag: String, from tags: [String]) -> [String] {
        let key = SidebarTagKey.key(for: tag)
        return tags.filter { SidebarTagKey.key(for: $0) != key }
    }
}
