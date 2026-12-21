import Foundation

/// The search panel's tags (⌘K, 21 Dec): every tag on the shelf by its key
/// (`SidebarTagKey`, so "menu bar", "Menu-Bar" and "menubar" are one tag),
/// in its most used spelling, with how many repos carry it. Built with the
/// panel's search index, again after a save.
struct TagSearchIndex {
    struct Hit: Equatable {
        let key: String
        let name: String
        let count: Int
    }

    /// `CatalogSave.revision` when it was built.
    let revision: Int
    /// Every tag, most used first.
    private let tags: [Hit]
    private let rows: [(project: ToolProject, keys: Set<String>)]

    static func current(_ index: TagSearchIndex?, projects: [ToolProject], revision: Int) -> TagSearchIndex {
        if let index, index.revision == revision { return index }
        return TagSearchIndex(projects, revision: revision)
    }

    init(_ projects: [ToolProject], revision: Int = 0) {
        self.revision = revision
        var counts: [String: Int] = [:]
        var spellings: [String: [String: Int]] = [:]
        var rows: [(project: ToolProject, keys: Set<String>)] = []
        for project in projects {
            var keys = Set<String>()
            for tag in project.tags {
                let key = SidebarTagKey.key(for: tag)
                guard !key.isEmpty else { continue }
                spellings[key, default: [:]][tag.lowercased(), default: 0] += 1
                keys.insert(key)
            }
            for key in keys { counts[key, default: 0] += 1 }
            rows.append((project, keys))
        }
        tags = counts.map { key, count in
            let name = spellings[key]?.max { a, b in
                a.value != b.value ? a.value < b.value : a.key > b.key
            }?.key ?? key
            return Hit(key: key, name: name, count: count)
        }.sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
        self.rows = rows
    }

    /// A leading # searches tags only.
    static func isTagQuery(_ query: String) -> Bool {
        query.trimmingCharacters(in: .whitespaces).hasPrefix("#")
    }

    /// The typed text as a tag key: "#Menu Bar" gives "menubar". Only the
    /// first # is dropped, so "#c#" still finds c#.
    static func key(of query: String) -> String {
        var text = query.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        return SidebarTagKey.key(for: text)
    }

    /// Tags whose key holds `key`: the exact one first, then those that start
    /// with it, then the rest, each most used first. No key: the most used.
    func tags(matching key: String, limit: Int) -> [Hit] {
        guard !key.isEmpty else { return Array(tags.prefix(limit)) }
        func rank(_ hit: Hit) -> Int { hit.key == key ? 0 : hit.key.hasPrefix(key) ? 1 : 2 }
        let found = tags.filter { $0.key.contains(key) }.sorted { a, b in
            let (ra, rb) = (rank(a), rank(b))
            if ra != rb { return ra < rb }
            return a.count != b.count ? a.count > b.count : a.name < b.name
        }
        return Array(found.prefix(limit))
    }

    /// Repos with a tag whose key holds `key`, in the order given: those with
    /// exactly that tag first.
    func repos(taggedLike key: String) -> [ToolProject] {
        guard !key.isEmpty else { return [] }
        let hits = rows.filter { row in row.keys.contains { $0.contains(key) } }
        return hits.filter { $0.keys.contains(key) }.map(\.project)
            + hits.filter { !$0.keys.contains(key) }.map(\.project)
    }
}
