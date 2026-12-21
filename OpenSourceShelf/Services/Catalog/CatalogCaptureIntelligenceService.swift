import Foundation
import SwiftData

/// Links a newly saved catalog project to the GRDB intelligence layer (metadata only — no clone).
enum CatalogCaptureIntelligenceService {
    /// `prefetched`: the GitHub info the caller just read for this repo, so the
    /// metadata store reuses it instead of asking GitHub a second time (the
    /// unauthenticated limit is 60 requests an hour).
    @MainActor
    static func upsertFromCatalogSave(_ project: ToolProject, prefetched: GitHubRepoInfo? = nil) {
        let githubURL = project.githubURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !githubURL.isEmpty else { return }
        // The row can be deleted before this task runs, and again while the
        // GitHub read is in flight. Keep the id and re-fetch. Reading a
        // deleted model is a fatal SwiftData error.
        let projectID = project.id
        let context = project.modelContext

        // @MainActor task: the bridge reads the SwiftData model (main-context
        // bound), and reading a @Model off the main actor races main-thread
        // writes — e.g. Capture Assist filling the same row right after save.
        // The GitHub round trip in ingestMetadata still suspends off-main.
        Task { @MainActor in
            guard let context, let live = LiveProject.fetch(projectID, in: context) else { return }
            do {
                try IntelligenceDatabase.shared.initialize()
                _ = try IntelligenceRepositoryBridge.createIntelligenceRepositoryIfNeeded(for: live)
                _ = try await RepositoryIngestionService.ingestMetadata(githubURL: githubURL, prefetched: prefetched)
                ProjectFitsRunner.metadataChanged()
                guard LiveProject.fetch(projectID, in: context) != nil else { return }
                AppRefreshBus.emit(.catalogStateUpdated)
            } catch {
                #if DEBUG
                print("[reshelf] Catalog intelligence upsert failed: \(error)")
                #endif
            }
        }
    }

    /// Refresh Info and Pull: the GitHub info just read goes into the store
    /// too, with no second request, and one bus bump for the lot.
    @MainActor
    /// `githubURL` is the link the info was read for: a repo whose link was
    /// edited since is skipped, so one repo's info never lands on another.
    static func recordRefreshed(_ refreshed: [(id: UUID, githubURL: String, info: GitHubRepoInfo)],
                                in context: ModelContext) async {
        guard !refreshed.isEmpty, (try? IntelligenceDatabase.shared.initialize()) != nil else { return }
        var wrote = false
        for (id, asked, info) in refreshed {
            guard let live = LiveProject.fetch(id, in: context),
                  GitHubRepositoryURL.dedupKey(for: live.githubURL) == GitHubRepositoryURL.dedupKey(for: asked)
            else { continue }
            let githubURL = asked.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !githubURL.isEmpty else { continue }
            do {
                _ = try IntelligenceRepositoryBridge.createIntelligenceRepositoryIfNeeded(for: live)
                _ = try await RepositoryIngestionService.ingestMetadata(githubURL: githubURL, prefetched: info)
                wrote = true
            } catch {
                #if DEBUG
                print("[reshelf] Refreshed metadata not stored: \(error)")
                #endif
            }
        }
        if wrote {
            ProjectFitsRunner.metadataChanged()
            AppRefreshBus.emit(.catalogStateUpdated)
        }
    }
}
