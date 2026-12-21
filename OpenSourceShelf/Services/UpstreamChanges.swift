import Foundation

/// What changed upstream, shown before a Pull (21 Dec, after duo-updater's
/// release notes): the newest commits on GitHub that the clone does not have
/// yet. One GitHub request, the commit list from upstream's tip (newest
/// first, about 45 KB for 10), read up to the clone's own commit. GitHub's
/// compare answer would be exact but carries every changed file (450 KB and
/// more), so it is only the link for "see all". Kept for the session per repo
/// and commit pair, so going back to a repo asks GitHub nothing.
enum UpstreamChanges {
    struct Change: Equatable, Sendable {
        let title: String
        let date: Date?
    }

    struct Summary: Equatable, Sendable {
        /// Newest first, at most `shown`.
        let changes: [Change]
        /// More new commits than are listed (or the clone's commit was not reached).
        let hasMore: Bool
        /// GitHub's page with every change between the two commits.
        let compareURL: URL
    }

    static let shown = 5
    /// Merge commits are skipped, so ask for a few more than are shown.
    static let pageSize = 15

    /// Pure: GitHub's commit list (newest first) to what the panel shows.
    /// Merge commits repeat their branch's titles and are left out; the same
    /// title shows once.
    static func summary(from data: Data, localSHA: String, compareURL: URL) -> Summary? {
        struct Item: Decodable {
            struct Parent: Decodable { let sha: String }
            struct Who: Decodable { let date: String? }
            struct Commit: Decodable { let message: String; let committer: Who? }
            let sha: String
            let parents: [Parent]
            let commit: Commit
        }
        guard let items = try? JSONDecoder().decode([Item].self, from: data) else { return nil }
        var changes: [Change] = []
        var titles = Set<String>()
        var reachedClone = false
        for item in items {
            if item.sha.caseInsensitiveCompare(localSHA) == .orderedSame {
                reachedClone = true
                break
            }
            guard item.parents.count < 2 else { continue }
            let title = item.commit.message.split(whereSeparator: \.isNewline).first
                .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            guard !title.isEmpty, titles.insert(title).inserted else { continue }
            changes.append(Change(title: title, date: item.commit.committer?.date.flatMap(GitHubDate.parse)))
        }
        return Summary(changes: Array(changes.prefix(shown)),
                       hasMore: !reachedClone || changes.count > shown,
                       compareURL: compareURL)
    }

    @MainActor private static var known: [String: Summary] = [:]

    private static func key(_ slug: String, _ local: String, _ remote: String) -> String {
        "\(slug.lowercased())|\(local.lowercased())|\(remote.lowercased())"
    }

    /// This session's answer for the pair, if GitHub was asked already.
    @MainActor
    static func cached(githubURL: String, localSHA: String, remoteSHA: String) -> Summary? {
        guard let (owner, repo) = GitHubRepositoryURL.ownerAndRepo(from: githubURL) else { return nil }
        return known[key("\(owner)/\(repo)", localSHA, remoteSHA)]
    }

    /// Asks GitHub once per repo and commit pair. Nil when the link is not a
    /// GitHub repo or the answer cannot be read; throws GitHub's own errors
    /// (rate limit, no network) so the panel can say why.
    @MainActor
    static func load(githubURL: String, localSHA: String, remoteSHA: String) async throws -> Summary? {
        guard let (owner, repo) = GitHubRepositoryURL.ownerAndRepo(from: githubURL),
              let api = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/commits?sha=\(remoteSHA)&per_page=\(pageSize)"),
              let compare = URL(string: "https://github.com/\(owner)/\(repo)/compare/\(localSHA)...\(remoteSHA)")
        else { return nil }
        let slot = key("\(owner)/\(repo)", localSHA, remoteSHA)
        if let summary = known[slot] { return summary }
        let data = try await QuickCaptureService.getJSON(from: api, context: "\(owner)/\(repo)")
        guard let summary = summary(from: data, localSHA: localSHA, compareURL: compare) else { return nil }
        known[slot] = summary
        return summary
    }
}
