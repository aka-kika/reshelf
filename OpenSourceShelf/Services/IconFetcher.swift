import Foundation
import SwiftData

enum IconFetcher {
    /// One download per owner, at most four at once (review A17: a big shelf
    /// started one request per repo, all at the same moment).
    private static let lock = NSLock()
    private static var queue = IconQueue(limit: 4)
    private static var contexts: [String: ModelContext] = [:]
    /// Icons arrive in bursts: one catalog save for each burst, not each icon.
    private static var pendingSave: DispatchWorkItem?

    /// Derives the avatar URL from a GitHub repo URL and downloads the icon into the model.
    static func fetch(for project: ToolProject, in context: ModelContext) {
        guard !project.githubURL.isEmpty, project.iconData == nil,
              let ownerRepo = GitHubRepositoryURL.ownerAndRepo(from: project.githubURL) else { return }

        // The avatar belongs to the owner. One that failed recently is left alone,
        // so a relaunch or a bulk import does not ask again for every repo.
        let owner = ownerRepo.owner
        guard IconFailureLog().shouldTry(owner: owner) else { return }

        lock.lock()
        contexts[owner.lowercased()] = context
        let start = queue.add(project.id, owner: owner)
        let spelled = start.map { queue.owner(for: $0) }
        lock.unlock()
        spelled.forEach(download)
    }

    private static func download(owner: String) {
        guard let avatarURL = URL(string: "https://github.com/\(owner).png?size=64") else {
            finish(owner: owner, icon: nil)
            return
        }
        let failures = IconFailureLog()
        URLSession.shared.dataTask(with: avatarURL) { data, response, error in
            // No answer at all (offline, timeout) is not remembered: the next launch may work.
            guard error == nil, let httpResponse = response as? HTTPURLResponse else {
                finish(owner: owner, icon: nil)
                return
            }
            guard httpResponse.statusCode == 200,
                  let data = data,
                  let resized = IconRules.resizedPNG(data, maxSide: 64) else {
                failures.recordFailure(owner: owner)
                finish(owner: owner, icon: nil)
                return
            }
            failures.clear(owner: owner)
            finish(owner: owner, icon: resized)
        }.resume()
    }

    /// Hands the icon to every repo that waited for this owner and starts the
    /// next owners in line.
    private static func finish(owner: String, icon: Data?) {
        lock.lock()
        let key = owner.lowercased()
        let context = contexts.removeValue(forKey: key)
        let (projects, start) = queue.finish(owner: owner)
        let spelled = start.map { queue.owner(for: $0) }
        lock.unlock()
        spelled.forEach(download)

        guard let icon, let context, !projects.isEmpty else { return }
        DispatchQueue.main.async {
            // Re-fetch by id instead of touching a captured model: a project can
            // be deleted while the download is in flight (bulk import + Remove
            // Duplicate Repos is the common case), and reading or writing a
            // deleted PersistentModel is a fatal error.
            var changed = false
            for projectID in projects {
                var descriptor = FetchDescriptor<ToolProject>(predicate: #Predicate { $0.id == projectID })
                descriptor.fetchLimit = 1
                guard let live = try? context.fetch(descriptor).first, live.iconData == nil else { continue }
                live.iconData = icon
                changed = true
            }
            if changed { scheduleSave(context) }
        }
    }

    /// Main thread only.
    private static func scheduleSave(_ context: ModelContext) {
        pendingSave?.cancel()
        let work = DispatchWorkItem {
            pendingSave = nil
            CatalogSave.save(context)
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    static func fetchAll(for projects: [ToolProject], in context: ModelContext) {
        for project in projects where project.iconData == nil {
            fetch(for: project, in: context)
        }
    }
}
