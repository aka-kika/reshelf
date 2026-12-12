import Foundation
import SwiftData

/// Fits agents checked (Kika, 21-22 Nov: "remove fits from the my repos fits
/// after they check them ... so next session its not reading same fits
/// again"). After reading one of her repos' fits, the reshelf skill's
/// `shelf.py fits <repo> --hide <name>` (or `--used`) adds one JSON line here:
/// `{"myRepo": "owner/name", "repo": "owner/name", "action": "hide", "name": "…", "at": "…"}`.
///
/// Agents never write the store: reshelf reads this file at launch and
/// whenever it comes to the front, does what its own "Hide from <repo> Fits"
/// does (`RepoFit.isHidden`), after a labelled backup, and removes what it
/// applied. A line for a repo not under My Repos stays until it is; a line
/// for a fit that is no longer on the list has nothing left to hide and goes.
/// Same file handling as `UsedInbox`.
enum FitsInbox {
    struct Entry: Codable, Equatable, Hashable {
        var myRepo: String
        var repo: String
        var action: String?
        var name: String?
        var at: String?
    }

    /// Tests point this at a temp file.
    static var fileOverride: URL?

    static var fileURL: URL {
        fileOverride ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("reshelf", isDirectory: true)
            .appendingPathComponent("fits-inbox.jsonl")
    }

    /// One entry per readable hide line; blank, broken or other lines are
    /// skipped here (`drain` never deletes them: see `classify`).
    static func parse(_ text: String) -> [Entry] {
        classify(text).entries
    }

    /// Splits the text into hide entries and the lines that could not be used
    /// (broken JSON, a missing repo, an action other than hide). Blank lines
    /// are neither.
    static func classify(_ text: String) -> (entries: [Entry], rejected: [String]) {
        var entries: [Entry] = []
        var rejected: [String] = []
        let decoder = JSONDecoder() // one per pass, not one per line (review C, M8)
        for line in text.split(whereSeparator: \.isNewline) {
            if line.allSatisfy(\.isWhitespace) { continue }
            guard let entry = try? decoder.decode(Entry.self, from: Data(line.utf8)) else {
                rejected.append(String(line))
                continue
            }
            let mine = entry.myRepo.trimmingCharacters(in: .whitespaces)
            let repo = entry.repo.trimmingCharacters(in: .whitespaces)
            guard !mine.isEmpty, !repo.isEmpty, (entry.action ?? "hide") == "hide" else {
                rejected.append(String(line))
                continue
            }
            entries.append(Entry(myRepo: mine, repo: repo, action: "hide", name: entry.name, at: entry.at))
        }
        return (entries, rejected)
    }

    /// The fits a line names: her repo by `owner/name` (any case), the shelf
    /// repo by its GitHub key. Returns the fits still to hide, and the entries
    /// whose repo is not under My Repos. A repo renamed on GitHub is found by
    /// its name alone when exactly one of her repos (or, within her repo,
    /// exactly one fit) has that name; otherwise the line waits or drops as
    /// before. A name two fits share waits too.
    static func match(_ entries: [Entry], repos: [MyRepo], fits: [RepoFit]) -> (hide: [RepoFit], unmatched: [Entry]) {
        func name(_ fullName: String) -> String {
            fullName.lowercased().split(separator: "/").last.map(String.init) ?? fullName.lowercased()
        }
        var repoIDs: [String: UUID] = [:]
        var idsByName: [String: [UUID]] = [:]
        for repo in repos {
            repoIDs[repo.fullName.lowercased()] = repo.id
            idsByName[name(repo.fullName), default: []].append(repo.id)
        }
        var byRepo: [UUID: [String: RepoFit]] = [:]
        var byRepoName: [UUID: [String: [RepoFit]]] = [:]
        for fit in fits {
            byRepo[fit.myRepoID, default: [:]][fit.repoKey] = fit
            byRepoName[fit.myRepoID, default: [:]][name(fit.repoKey), default: []].append(fit)
        }
        var hide: [RepoFit] = []
        var seen = Set<ObjectIdentifier>()
        var unmatched: [Entry] = []
        for entry in entries {
            var found = repoIDs[entry.myRepo.lowercased()]
            if found == nil, entry.myRepo.contains("/"), let same = idsByName[name(entry.myRepo)], same.count == 1 {
                found = same[0]
            }
            guard let id = found else {
                unmatched.append(entry)
                continue
            }
            let link = entry.repo.contains("/") && !entry.repo.contains("://")
                ? "https://github.com/" + entry.repo : entry.repo
            let key = GitHubRepositoryURL.dedupKey(for: link)
            var fit = byRepo[id]?[key]
            if fit == nil, key.contains("/"), let same = byRepoName[id]?[name(key)] {
                guard same.count == 1 else {
                    // Two fits share the name: wait until one of them goes.
                    unmatched.append(entry)
                    continue
                }
                fit = same[0]
            }
            guard let fit, !fit.isHidden, seen.insert(ObjectIdentifier(fit)).inserted else { continue }
            hide.append(fit)
        }
        return (hide, unmatched)
    }

    /// The file handling, shared with `UsedInbox` (`AgentInbox`).
    static var inbox: AgentInbox<Entry> { AgentInbox(fileURL: fileURL, classify: classify) }
    /// The last quiet pass, with her repos then (`AgentInbox.QuietState`).
    nonisolated(unsafe) static var quiet: AgentInbox<Entry>.QuietState?

    /// Reads and applies the file (`AgentInbox.drain`); returns how many fits
    /// it hid. A hidden fit stays hidden, lines for repos not under My Repos
    /// wait, and lines that cannot be used go to `fits-inbox.rejected.jsonl`,
    /// never deleted.
    @MainActor
    @discardableResult
    static func drain(in context: ModelContext) -> Int {
        var repos: [MyRepo] = []
        var fits: [RepoFit] = []
        return inbox.drain(quiet: &quiet, catalog: {
            repos = ProjectFitsService.repos(in: context)
            fits = (try? context.fetch(FetchDescriptor<RepoFit>())) ?? []
            // Her repos and every fit (second look 1): a line that waits for
            // a fit (two share a name, or none yet) is read again after a
            // fits run, Keep, Show Again or a restore, not only on a restart.
            return Set(repos.map { $0.fullName.lowercased() })
                .union(fits.map { "fit \($0.myRepoID) \($0.repoKey) \($0.isHidden)" })
        }, apply: { entries in
            let result = match(entries, repos: repos, fits: fits)
            if !result.hide.isEmpty {
                // No labelled backup: restore cannot undo a hide (its merge
                // skips repos already under My Repos), and every agent session
                // would use one of the 40 slots. Show Hidden Fits is the undo,
                // as for Hide.
                for fit in result.hide { fit.isHidden = true }
                guard CatalogSave.save(context, "the fits agents hid") else {
                    // Not saved: take back only these (other unsaved edits
                    // stay) and keep the files for next time.
                    for fit in result.hide { fit.isHidden = false }
                    return nil
                }
                ProjectFitsService.refreshSnapshot(in: context)
            }
            return .init(count: result.hide.count, waiting: result.unmatched)
        })
    }

    /// A last line with no newline yet may be the skill still writing it
    /// (`InboxText.finishedText`).
    static func finishedText(_ data: Data, modified: Date?) -> (text: String, held: Bool) {
        InboxText.finishedText(data, modified: modified)
    }

    @discardableResult
    static func putBack(_ entries: [Entry]) -> Bool { inbox.putBack(entries) }

    /// Lines that could not be read, kept next to the inbox for her to look at.
    static var rejectedURL: URL { inbox.rejectedURL }

    @discardableResult
    static func appendRejected(_ lines: [String]) -> Bool { inbox.appendRejected(lines) }
}
