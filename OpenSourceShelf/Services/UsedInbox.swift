import Foundation
import SwiftData

/// "Used in <project>" from agents (round 3, Kika 11 Nov). When an agent
/// borrows code from a shelf repo, the reshelf skill's `shelf.py used` writes
/// the thank-you line into the project's ACKNOWLEDGEMENTS.md and adds one JSON
/// line here: `{"repo": "owner/name", "project": "Localpen", "what": "…", "at": "…"}`.
///
/// The app owns the catalog, so agents never write the store: reshelf reads
/// this file at launch and whenever it comes to the front, marks the repos,
/// saves (which also backs up) and removes what it applied. A line for a repo
/// that is not on the shelf stays in the file until it is.
enum UsedInbox {
    struct Entry: Codable, Equatable, Hashable {
        var repo: String
        var project: String
        var what: String?
        var at: String?
    }

    /// Tests point this at a temp file.
    static var fileOverride: URL?

    static var fileURL: URL {
        fileOverride ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("reshelf", isDirectory: true)
            .appendingPathComponent("used-inbox.jsonl")
    }

    /// One entry per readable line; blank or broken lines are skipped here
    /// (`drain` never deletes them: see `classify`).
    static func parse(_ text: String) -> [Entry] {
        classify(text).entries
    }

    /// Splits the text into entries and the lines that could not be used
    /// (broken JSON, a missing repo or project). Blank lines are neither.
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
            let repo = entry.repo.trimmingCharacters(in: .whitespaces)
            let project = entry.project.trimmingCharacters(in: .whitespaces)
            guard !repo.isEmpty, !project.isEmpty else {
                rejected.append(String(line))
                continue
            }
            entries.append(Entry(repo: repo, project: project, what: entry.what, at: entry.at))
        }
        return (entries, rejected)
    }

    /// One mark `apply` made, so a failed save can take back exactly that.
    struct Mark {
        let project: ToolProject
        let name: String
    }

    /// Marks each entry's repo as used in its project (once per project, any
    /// case). Returns the marks it made and the entries whose repo is not on
    /// the shelf. A repo renamed on GitHub (the line says `old-owner/name`, the
    /// shelf now has `new-owner/name`) is found by its name when exactly one
    /// shelf repo has that name; otherwise the line waits.
    static func apply(_ entries: [Entry], to projects: [ToolProject]) -> (marks: [Mark], unmatched: [Entry]) {
        var byKey: [String: [ToolProject]] = [:]
        for project in projects where !project.githubURL.isEmpty {
            byKey[GitHubRepositoryURL.cachedDedupKey(for: project.githubURL), default: []].append(project)
        }
        var byName: [String: [String]] = [:]
        for key in byKey.keys {
            let parts = key.split(separator: "/")
            if parts.count == 2 { byName[String(parts[1]), default: []].append(key) }
        }
        var marks: [Mark] = []
        var unmatched: [Entry] = []
        for entry in entries {
            let link = entry.repo.contains("/") && !entry.repo.contains("://")
                ? "https://github.com/" + entry.repo : entry.repo
            let key = GitHubRepositoryURL.dedupKey(for: link)
            var found = byKey[key] ?? []
            if found.isEmpty {
                // owner/repo of a renamed repo, or a hand-written bare name.
                let parts = key.split(separator: "/")
                if (1...2).contains(parts.count), let same = byName[String(parts[parts.count - 1])], same.count == 1 {
                    found = byKey[same[0]] ?? []
                }
            }
            guard !found.isEmpty else {
                unmatched.append(entry)
                continue
            }
            for row in found where !row.isUsed(in: entry.project) {
                row.usedIn.append(entry.project)
                marks.append(Mark(project: row, name: entry.project))
            }
        }
        return (marks, unmatched)
    }

    /// The file handling, shared with `FitsInbox` (`AgentInbox`).
    static var inbox: AgentInbox<Entry> { AgentInbox(fileURL: fileURL, classify: classify) }
    /// The last quiet pass, with the shelf's keys then (`AgentInbox.QuietState`).
    nonisolated(unsafe) static var quiet: AgentInbox<Entry>.QuietState?
    /// Times a pass read the whole catalog (tests count them).
    nonisolated(unsafe) static var catalogReads = 0

    /// Reads and applies the file (`AgentInbox.drain`): marks are applied
    /// once per project, lines for repos not on the shelf wait, and lines
    /// that cannot be used go to `used-inbox.rejected.jsonl`, never deleted.
    @MainActor
    @discardableResult
    static func drain(in context: ModelContext) -> Int {
        var projects: [ToolProject] = []
        return inbox.drain(quiet: &quiet, revision: {
            // Every link or name change and every import ends in CatalogSave;
            // an add or a remove changes the count; unsaved edits: read.
            guard !context.hasChanges,
                  let count = try? context.fetchCount(FetchDescriptor<ToolProject>()) else { return nil }
            return "\(CatalogSave.revision) \(count)"
        }, catalog: {
            catalogReads += 1
            projects = (try? context.fetch(FetchDescriptor<ToolProject>())) ?? []
            var shelf = Set<String>()
            for project in projects where !project.githubURL.isEmpty {
                shelf.insert(GitHubRepositoryURL.cachedDedupKey(for: project.githubURL))
            }
            return shelf
        }, apply: { entries in
            let result = apply(entries, to: projects)
            if !result.marks.isEmpty, !CatalogSave.save(context, "the Reshelfed records") {
                // Not saved: take back only these marks (other unsaved edits
                // stay) and keep the files for next time.
                for mark in result.marks {
                    if let i = mark.project.usedIn.lastIndex(of: mark.name) { mark.project.usedIn.remove(at: i) }
                }
                return nil
            }
            return .init(count: result.marks.count, waiting: result.unmatched)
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
