import Foundation
import SwiftData

/// Re-reads GitHub facts for repos already on the shelf (Shelf → Refresh Repo
/// Info, and after a clone is pulled).
///
/// Only what GitHub owns is overwritten: star count, license, last activity
/// date. The description and website are filled only when empty, because the
/// user may have edited them; a repo's own Refresh Info (right-click, Kika
/// 21 Dec) takes GitHub's description too. Tags, notes, category and shelf
/// are never touched.
@MainActor
enum RepoInfoRefreshService {
    struct Result {
        var checked = 0
        var starsChanged = 0
        var licensesChanged = 0
        var descriptionsChanged = 0
        /// Repos GitHub answered 404 for (deleted, renamed away, or private).
        var notFound: [ToolProject] = []
        var failed = 0
        /// Set when GitHub's rate limit stopped the run early.
        var rateLimitMessage: String?
    }

    /// GitHub requests in flight at once: quick, and well inside the limits.
    private static let parallelRequests = 6

    /// Repos on `shelf` that have a GitHub link and no local clone. Cloned
    /// repos refresh when they are pulled.
    /// What to say when nothing on the shelf can be refreshed. A repo with no
    /// GitHub link is not "cloned".
    static func noCandidateNotice(shelf: ProjectStatus, in projects: [ToolProject]) -> String {
        let onShelf = projects.filter { $0.status == shelf }
        let withLink = onShelf.filter { !$0.githubURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if onShelf.isEmpty { return "Nothing on \(shelf.displayName)." }
        if withLink.isEmpty { return "No \(shelf.displayName) repo has a GitHub link to refresh." }
        let missing = onShelf.count - withLink.count
        var text = "Every \(shelf.displayName) repo with a GitHub link is cloned. Clones refresh when you pull them."
        if missing > 0 {
            text += missing == 1
                ? " 1 has no GitHub link."
                : " \(missing) have no GitHub link."
        }
        return text
    }

    static func candidates(on shelf: ProjectStatus, in projects: [ToolProject]) -> [ToolProject] {
        projects.filter {
            $0.status == shelf
                && !$0.githubURL.trimmingCharacters(in: .whitespaces).isEmpty
                && !CatalogCloneService.isCloned($0)
        }
    }

    /// One finished GitHub request, tagged with the position of its project.
    private struct Fetched: Sendable {
        let position: Int
        let outcome: Swift.Result<GitHubRepoInfo, Error>
    }

    /// Fetches and applies fresh info for `projects`, saving once at the end.
    /// `progress` gets (done, total) after each repo.
    static func refresh(_ projects: [ToolProject],
                        context: ModelContext,
                        replacingDescription: Bool = false,
                        progress: @escaping (Int, Int) -> Void = { _, _ in }) async -> Result {
        var result = Result()
        // Plain values cross into the network tasks; the models stay on main.
        // Rows can be deleted during the requests, so each result looks its row
        // up again by id instead of using `projects`.
        let urls = projects.map(\.githubURL)
        let ids = projects.map(\.id)
        var notFoundIDs: [UUID] = []
        var refreshed: [(id: UUID, githubURL: String, info: GitHubRepoInfo)] = []
        var nextPosition = 0
        var done = 0

        await withTaskGroup(of: Fetched.self) { group in
            // Keep `parallelRequests` in flight: start that many, then one more
            // each time one finishes.
            while nextPosition < min(parallelRequests, urls.count) {
                let position = nextPosition
                let url = urls[position]
                group.addTask { await fetch(url, position: position) }
                nextPosition += 1
            }

            for await fetched in group {
                let id = ids[fetched.position]
                switch fetched.outcome {
                case .success(let info):
                    // A link edited while the request ran belongs to another
                    // repo now: its info is not this answer (light review, 21 Dec).
                    let asked = urls[fetched.position]
                    if let project = LiveProject.fetch(id, in: context),
                       GitHubRepositoryURL.dedupKey(for: project.githubURL) == GitHubRepositoryURL.dedupKey(for: asked) {
                        apply(info, to: project, replacingDescription: replacingDescription, result: &result)
                        result.checked += 1
                        refreshed.append((id, asked, info))
                    }
                case .failure(let error):
                    switch error as? CaptureError {
                    case .notFound:
                        notFoundIDs.append(id)
                    case .rateLimited(let resetText):
                        result.rateLimitMessage = "GitHub's request limit was reached"
                            + (resetText.map { "; it resets \($0)" } ?? "")
                            + ". Adding a token in Settings → Capture raises it."
                    default:
                        result.failed += 1
                    }
                }
                done += 1
                progress(done, urls.count)

                if nextPosition < urls.count, result.rateLimitMessage == nil {
                    let position = nextPosition
                    let url = urls[position]
                    group.addTask { await fetch(url, position: position) }
                    nextPosition += 1
                }
            }
        }

        if result.checked > 0 { CatalogSave.save(context) }
        // The language, topics and archived flag live in the GitHub info
        // store: the Metadata line, the Language filter and Fits read them
        // there (review 21 Dec: Refresh Info and Pull left them as they were).
        await CatalogCaptureIntelligenceService.recordRefreshed(refreshed, in: context)
        // Resolved after the last await, so the caller gets only live rows.
        result.notFound = notFoundIDs.compactMap { LiveProject.fetch($0, in: context) }
        return result
    }

    private nonisolated static func fetch(_ url: String, position: Int) async -> Fetched {
        do {
            return Fetched(position: position,
                           outcome: .success(try await QuickCaptureService.fetchRepoInfo(githubURL: url)))
        } catch {
            return Fetched(position: position, outcome: .failure(error))
        }
    }

    private static func apply(_ info: GitHubRepoInfo, to project: ToolProject,
                              replacingDescription: Bool, result: inout Result) {
        if let count = info.stars {
            let stars = GitHubRepoInfo.formattedStars(count)
            if stars != project.stars {
                project.stars = stars
                result.starsChanged += 1
            }
        }
        let license = GitHubRepoInfo.licenseToStore(current: project.license, fetched: info.licenseText)
        if license != project.license {
            project.license = license
            result.licensesChanged += 1
        }
        if let pushed = info.pushedAt.flatMap(GitHubDate.parse) {
            project.lastUpdatedDate = pushed
        }
        if let description = info.cleanDescription, !description.isEmpty,
           project.shortDescription.trimmingCharacters(in: .whitespaces).isEmpty
            || (replacingDescription && description != project.shortDescription) {
            result.descriptionsChanged += 1
            project.shortDescription = description
        }
        if project.websiteURL.trimmingCharacters(in: .whitespaces).isEmpty,
           let homepage = info.homepage, !homepage.isEmpty {
            project.websiteURL = WebLink.normalized(homepage)
        }
    }
}
