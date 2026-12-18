import SwiftUI
import SwiftData

struct InspectView: View {
    let project: ToolProject
    /// Why this repo fits one of Kika's repos, while that repo is picked
    /// under My Repos (Project fits). Nil everywhere else.
    struct WhyItFits: Equatable {
        let repoName: String
        let why: String
        let isNew: Bool
    }
    var whyItFits: WhyItFits? = nil
    /// Called after the project is deleted so the owner clears its selection —
    /// otherwise the stale selection keeps pointing at a row that no longer
    /// exists.
    var onDelete: (() -> Void)? = nil
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var appRefreshStore: AppRefreshStore
    @AppStorage(LicenseInfo.warnStorageKey) private var warnOnStrictLicense = true
    @Query private var appSettingsQuery: [AppSettings]
    @Query(sort: \CatalogFolder.sortIndex) private var folders: [CatalogFolder]
    @State private var isEditing: Bool = false
    @State private var githubMetadata: RepositoryMetadataRecord?
    @State private var isCloningLocalCopy = false
    @State private var localCopyNotice: String?
    @State private var cloneUpdateStatus: CatalogCloneService.UpdateStatus?
    @State private var isCheckingUpdates = false
    @State private var isPulling = false
    @ObservedObject private var cloneEdits = CloneEditsStore.shared
    @State private var isConfirmingDelete = false

    private var currentFolder: CatalogFolder? {
        guard let id = project.folderID else { return nil }
        return folders.first { $0.id == id }
    }

    private func loadGitHubMetadata() async {
        let githubURL = project.githubURL
        let projectName = project.name
        let metadata = await Task.detached(priority: .userInitiated) {
            InspectDetailLoader.loadGitHubMetadata(githubURL: githubURL, projectName: projectName)
        }.value
        guard !Task.isCancelled else { return }
        githubMetadata = metadata
    }

    private var inspectorSettings: AppSettings {
        appSettingsQuery.first ?? AppSettings()
    }

    var body: some View {
        VStack(spacing: 0) {
            AlignedSplitColumnHeader(trailingInset: ShelfLayout.inspectorToggleRoom - 4, sideInset: 20) {
                HStack(spacing: 10) {
                    ProjectIcon(project: project, size: 28)

                    Text(project.name)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(ShelfTheme.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .layoutPriority(1)

                    // The shelf as its sidebar icon, no pill and no words
                    // (Kika, 29 Nov: "use icon no text ... less noise").
                    ShelfMark(status: project.status)

                    Spacer(minLength: 0)
                }
            }

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    if let whyItFits {
                        whyItFitsSection(whyItFits)
                    }
                    metadataSection

                    if !project.longDescription.isEmpty {
                        Divider().padding(.vertical, 16)
                        sectionTitle("Description")
                        Text(GitHubText.clean(project.longDescription))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineSpacing(4)
                    }

                    // Render configurable inspector sections in user-defined order.
                    ForEach(inspectorSettings.inspectorSectionOrder) { section in
                        inspectorSectionContent(section)
                    }

                    // Local copy — clone the repo to disk. Always shown now; the
                    // richer v2 clone/fetch section that used to replace it is gone.
                    Divider().padding(.vertical, 12)
                    localCopySection

                    Divider().padding(.vertical, 12)
                    HStack {
                        Text("Added")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(project.addedDate, format: .dateTime.day().month().year())
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }

                    // Only shown when it's known: an entry captured before the field
                    // existed, and never cloned, genuinely has no date — and a blank
                    // row reads as "never updated", which would be a lie.
                    if let updated = project.lastUpdatedDate {
                        HStack {
                            Text("Updated on GitHub")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(updated, format: .dateTime.day().month().year())
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .help("When the repo itself last changed on GitHub: \(updated.formatted(date: .long, time: .shortened))")
                        }
                        .padding(.top, 2)
                    }

                    // Membership belongs with the rest of a project's facts. Only
                    // when it's in one — every project having a blank Folder row
                    // would suggest the field is expected to be filled.
                    if let folder = currentFolder {
                        HStack {
                            Text("Folder")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Label(folder.name, systemImage: "folder")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .help("Grouped under \(folder.name). Right-click the row in the list to change it.")
                        }
                        .padding(.top, 2)
                    }

                    // The UI mark and Reshelfed (round 3): only when set, like Folder.
                    if project.likesUI {
                        HStack {
                            Text("UI")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Label("You like its look", systemImage: ReshelfMarks.uiSymbol)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .help("Agents study its look first. Right-click the row in the list to change it.")
                        }
                        .padding(.top, 2)
                    }
                    if project.isUsed {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Reshelfed in")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Spacer()
                            HStack(spacing: 4) {
                                ReshelfOwlMark(size: 11)
                                Text(project.usedIn.joined(separator: ", "))
                                    .multilineTextAlignment(.trailing)
                            }
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .help("Code from it went into these projects of yours, with a thank-you line in their ACKNOWLEDGEMENTS.md.")
                        }
                        .padding(.top, 2)
                    }
                }
                .padding(20)
            }
            .quietScrollBars()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            // Edit and Delete in a foot like the list's, on the same line: they
            // were the last scroll row and got cut by the window's edge.
            // Delete sits alone at the right end.
            ColumnFoot(sideInset: 20) {
                Button(action: { presentSheetAfterEndingTextEditing { isEditing = true } }) {
                    Label("Edit", systemImage: "pencil")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Edit \(project.name)")

                // The one that takes it away stands alone, last (the manual).
                Spacer(minLength: 0)

                Button(role: .destructive, action: { isConfirmingDelete = true }) {
                    Label("Delete", systemImage: "trash")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Delete \(project.name)")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .confirmationDialog("Remove \(project.name)?", isPresented: $isConfirmingDelete) {
            // Most often only the clone is meant to go (Kika, 2026-10-03), so
            // offer that first when there is one.
            if CatalogCloneService.isCloned(project) {
                Button("Remove Local Clone Only", action: removeLocalCloneOnly)
            }
            Button("Remove from Catalog", role: .destructive, action: deleteProject)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(CatalogCloneService.isCloned(project)
                 ? "Remove Local Clone Only moves the cloned folder to the Trash and keeps the entry. Remove from Catalog takes the entry out (a backup is written first, so Restore from Backup can bring it back) and leaves the cloned folder on disk."
                 : "“\(project.name)” will be removed from your catalog. A backup is written first, so Restore from Backup can bring it back.")
        }
        .background(ShelfTheme.paper)
        .sheet(isPresented: $isEditing) {
            EditProjectSheet(project: project, isPresented: $isEditing)
        }
        // See presentSheetAfterEndingTextEditing: clear a wedged (claims-presented
        // but not-on-screen) Edit sheet so presentation recovers without a restart.
        .onReceive(NotificationCenter.default.publisher(for: .verifyWedgedSheets)) { _ in
            guard !NSApp.windows.contains(where: { $0.isVisible && $0.isSheet }) else { return }
            isEditing = false
        }
        .task(id: project.id) {
            await loadGitHubMetadata()
        }
        .onChange(of: appRefreshStore.catalogRevision) { _, _ in
            Task { await loadGitHubMetadata() }
        }
    }

    /// Renders a single inspector section by its enum case, respecting visibility and data availability.
    @ViewBuilder
    private func inspectorSectionContent(_ section: InspectorSection) -> some View {
        switch section {
        case .useCases:
            if !project.useCases.isEmpty, inspectorSettings.showInspectorUseCases {
                Divider().padding(.vertical, 16)
                sectionTitle("Use Cases")
                ForEach(project.useCases, id: \.self) { useCase in
                    useCaseRow(useCase)
                }
            }

        case .tags:
            if !project.tags.isEmpty, inspectorSettings.showInspectorTags {
                Divider().padding(.vertical, 16)
                sectionTitle("Tags")
                FlowLayout(spacing: 6) {
                    ForEach(project.tags, id: \.self) { tag in
                        Button {
                            NotificationCenter.default.post(
                                name: .selectSidebarTag,
                                object: SidebarTagRanking.key(for: tag)
                            )
                        } label: {
                            Text(tag)
                                .font(.system(size: 11))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(Color.primary.opacity(0.06))
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Show every repo tagged \(tag)")
                    }
                }
            }

        case .notes:
            if !project.notes.isEmpty, inspectorSettings.showInspectorNotes {
                Divider().padding(.vertical, 16)
                sectionTitle("Notes")
                Text(project.notes)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineSpacing(4)
            }

        case .personalNote:
            // Unlike other sections this renders even when empty — the collapsed
            // row is the only affordance for adding the note from the inspector.
            if inspectorSettings.showInspectorPersonalNote {
                Divider().padding(.vertical, 16)
                PersonalNoteSection(project: project)
            }

        case .github:
            if shouldShowGitHubMetadataSection, inspectorSettings.showInspectorGitHub {
                Divider().padding(.vertical, 12)
                githubMetadataSection
            }

        }
    }

    // MARK: - Sections

    private var metadataSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Metadata")
            if !project.githubURL.isEmpty {
                githubRow
            }
            if !project.websiteURL.isEmpty {
                metadataRow("Website", project.websiteURL) {
                    if let url = WebLink.url(project.websiteURL) {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            // A GitHub repo always says its license, in plain words: an empty
            // one is "No license", NOASSERTION is "Unclear license" (review
            // 18 Dec). The category shows even without stars or a license.
            let showsLicense = !project.license.isEmpty || hasGitHubURL
            if !project.stars.isEmpty || showsLicense || !project.category.isEmpty {
                HStack(spacing: 6) {
                    if !project.stars.isEmpty {
                        HStack(spacing: 3) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(.yellow)
                            Text(project.stars)
                                .font(.system(size: 11))
                        }
                    }
                    if !project.stars.isEmpty && showsLicense {
                        Text("·").foregroundStyle(.secondary)
                    }
                    if showsLicense {
                        Text(LicenseGroup.displayName(for: project.license))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .help(project.license.isEmpty ? "GitHub found no license" : project.license)
                        LicenseInfoButton(license: project.license)
                    }
                    if !project.category.isEmpty {
                        if !project.stars.isEmpty || showsLicense {
                            Text("·").foregroundStyle(.secondary)
                        }
                        Text(project.category)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            // An empty license on a GitHub repo means GitHub found none — that's
            // the riskiest case, so it gets the banner too, not silence.
            if warnOnStrictLicense, !project.license.isEmpty || hasGitHubURL {
                LicenseCautionBanner(license: project.license)
            }
        }
    }

    /// Same look as the other inspector parts, on a quiet tinted card so it
    /// reads as being about her project, not about the repo.
    private func whyItFitsSection(_ fit: WhyItFits) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                sectionTitle("Why it fits \(fit.repoName)")
                if fit.isNew {
                    Text("New")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            Text(fit.why)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
                .lineSpacing(3)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(ShelfTheme.accent.opacity(0.07)))
        .padding(.bottom, 14)
    }

    @ViewBuilder
    private var localCopySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                sectionTitle("Local Copy")
                // Same Cloned icon the list row shows, orange when the clone is behind.
                if CatalogCloneService.isCloned(project) {
                    Image(systemName: SidebarItem.clonedSymbol)
                        .font(.system(size: 11))
                        .foregroundStyle(cloneIsBehind ? Color.orange : .secondary)
                        .help(cloneIsBehind ? "Updates available — pull to update" : "Cloned to disk")
                }
            }

            if project.githubURL.trimmingCharacters(in: .whitespaces).isEmpty {
                Text("Add a GitHub URL to clone this repo.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else if CatalogCloneService.isCloned(project),
                      let dest = CatalogCloneService.destination(for: project) {
                // ~ for the home folder and a second line, so the category folder is never cut.
                Text((dest.path as NSString).abbreviatingWithTildeInPath)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .help(dest.path)

                cloneUpdateRow

                if cloneEdits.edited.contains(project.id) {
                    Label("Local edits: Pull skips this clone until they are committed or undone.",
                          systemImage: "pencil")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    Button("Reveal in Finder") { CatalogCloneService.revealInFinder(dest) }
                        .controlSize(.small)
                    let editors = CatalogCloneService.installedEditors()
                    Menu("Open in") {
                        ForEach(editors, id: \.name) { editor in
                            Button(editor.name) { CatalogCloneService.open(dest, inEditorAt: editor.appURL) }
                        }
                        Button("Terminal") { CatalogCloneService.openInTerminal(dest) }
                    }
                    .menuStyle(.borderlessButton)
                    .controlSize(.small)
                    .fixedSize()
                }
            } else if isCloningLocalCopy {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Cloning…").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            } else {
                Text("Clone a full copy into its category folder (\(CloneLocation.rootURL.lastPathComponent)/\(CatalogCloneService.categoryFolderName(for: project))/\(CatalogCloneService.destination(for: project)?.lastPathComponent ?? project.name)).")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                // The license beside every clone, always (not a setting).
                Text(LicenseGroup.cloneLine(for: project.license))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                // A real button, not a chip like the tags above it (look 3).
                Button("Clone Repo") { cloneLocalCopy() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }

            if let localCopyNotice {
                Text(localCopyNotice)
                    .font(.system(size: 10))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: project.id) { await autoCheckUpdatesIfCloned() }
        // Check Clones for Updates and Pull in the list announce what they
        // found per repo; without this the inspector kept an older answer.
        .onReceive(NotificationCenter.default.publisher(for: .cloneUpdateStatusKnown)) { note in
            guard let id = note.object as? String, id == project.id.uuidString,
                  !isCheckingUpdates, !isPulling else { return }
            let behind = (note.userInfo?["behind"] as? Bool) ?? false
            let status: CatalogCloneService.UpdateStatus = behind ? .updatesAvailable : .upToDate
            cloneUpdateStatus = status
            CatalogCloneService.rememberUpdateStatus(status, for: project.id)
        }
    }

    /// Up-to-date / updates-available / check / pull line for a cloned repo.
    @ViewBuilder
    private var cloneUpdateRow: some View {
        if isPulling {
            inlineProgress("Pulling…")
        } else if isCheckingUpdates {
            inlineProgress("Checking for updates…")
        } else {
            switch cloneUpdateStatus {
            case .upToDate:
                Label("Up to date", systemImage: "checkmark.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(.green)
            case .updatesAvailable:
                HStack(spacing: 8) {
                    Label("Updates available", systemImage: "arrow.down.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                    Button("Pull") { pullUpdates() }
                        .controlSize(.small)
                }
            case let .error(message):
                HStack(spacing: 6) {
                    Text(message)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Button("Check") { Task { await checkUpdates() } }
                        .controlSize(.small)
                }
            case nil:
                Button("Check for updates") { Task { await checkUpdates() } }
                    .controlSize(.small)
            }
        }
    }

    private func inlineProgress(_ text: String) -> some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.small)
            Text(text).font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    private func checkUpdates() async {
        isCheckingUpdates = true
        let id = project.id // the row may be deleted during the check
        let status = await CatalogCloneService.updateStatus(for: project)
        cloneUpdateStatus = status
        isCheckingUpdates = false
        // Keep the list row's "updates available" dot in sync with what we found.
        switch status {
        case .upToDate: broadcastBehind(false, id: id)
        case .updatesAvailable: broadcastBehind(true, id: id)
        case .error: break
        }
    }

    private func pullUpdates() {
        isPulling = true
        let id = project.id
        Task {
            do {
                try await CatalogCloneService.pull(project)
                await MainActor.run {
                    isPulling = false
                    cloneUpdateStatus = .upToDate
                    broadcastBehind(false, id: id) // clear the orange row dot now that it's current
                    CloneEditsStore.shared.set(id, hasEdits: false)
                }
            } catch {
                await MainActor.run {
                    isPulling = false
                    cloneUpdateStatus = .error(error.localizedDescription)
                    if case GitClientError.localChangesPresent = error { CloneEditsStore.shared.set(id, hasEdits: true) }
                }
            }
        }
    }

    /// Tell the list whether this repo's clone is behind upstream, so its row dot matches.
    private func broadcastBehind(_ behind: Bool, id: UUID? = nil) {
        NotificationCenter.default.post(
            name: .cloneUpdateStatusKnown,
            object: (id ?? project.id).uuidString,
            userInfo: ["behind": behind]
        )
    }

    /// Reuses this session's last answer for the repo, so selecting it again
    /// doesn't hit the network; Check and Pull still ask afresh.
    private func autoCheckUpdatesIfCloned() async {
        guard CatalogCloneService.isCloned(project) else { return }
        let id = project.id // the row may be deleted during git status
        // Local edits: one local git status when the repo is selected.
        await CloneEditsStore.shared.check(project)
        guard LiveProject.isAlive(project), cloneUpdateStatus == nil, !isCheckingUpdates else { return }
        if let known = CatalogCloneService.cachedUpdateStatus(for: id) {
            cloneUpdateStatus = known
            return
        }
        await checkUpdates()
    }

    private func cloneLocalCopy() {
        guard CloneLicenseConfirm.allows(name: project.name, license: project.license) else { return }
        isCloningLocalCopy = true
        localCopyNotice = nil
        Task {
            do {
                _ = try await CatalogCloneService.clone(project)
                await MainActor.run {
                    isCloningLocalCopy = false
                }
            } catch {
                await MainActor.run {
                    isCloningLocalCopy = false
                    localCopyNotice = error.localizedDescription
                }
            }
        }
    }

    private var githubMetadataSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("GitHub")

            if let githubMetadata {
                if let description = githubMetadata.description,
                   !description.isEmpty,
                   !descriptionDuplicatesCatalog(description) {
                    Text(GitHubText.clean(description))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineSpacing(3)
                }

                // Stars and license already show in the Metadata section up top —
                // this section only carries what the catalog entry doesn't.
                let extraTopics = githubTopicsNotInCatalog(from: githubMetadata)
                if !extraTopics.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(extraTopics, id: \.self) { topic in
                            Text(topic)
                                .font(.system(size: 10))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(Color.primary.opacity(0.06))
                                )
                        }
                    }
                }
            }
        }
    }

    private var hasGitHubURL: Bool {
        project.githubURL.lowercased().contains("github.com")
    }

    private var shouldShowGitHubMetadataSection: Bool {
        guard let githubMetadata else { return false }
        let hasUniqueDescription = (githubMetadata.description ?? "").isEmpty == false
            && !descriptionDuplicatesCatalog(githubMetadata.description ?? "")
        return !githubTopicsNotInCatalog(from: githubMetadata).isEmpty
            || hasUniqueDescription
    }

    private func descriptionDuplicatesCatalog(_ githubDescription: String) -> Bool {
        let catalog = normalizedComparableText(project.longDescription)
        let github = normalizedComparableText(githubDescription)
        guard !github.isEmpty else { return true }
        guard !catalog.isEmpty else { return false }
        return catalog == github
    }

    private func githubTopicsNotInCatalog(from metadata: RepositoryMetadataRecord) -> [String] {
        let catalogTags = Set(project.tags.map(normalizedComparableText))
        return decodeStringArray(metadata.topicsJSON).filter { topic in
            !catalogTags.contains(normalizedComparableText(topic))
        }
    }

    private func normalizedComparableText(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    // MARK: - Helpers

    private func useCaseRow(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            ZStack {
                Circle()
                    .fill(ShelfTheme.ink.opacity(0.06))
                    .frame(width: 18, height: 18)
                // Ink, not a second blue: the link color is for links (color check).
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(ShelfTheme.muted)
            }
            .padding(.top, 1)

            Text(text)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 3)
    }

    /// The GitHub link as owner/repo in full, never cut (Kika's look, 29 Nov: the
    /// cut https://github.com/ hid the owner). Copy is in its right-click menu; the
    /// copy button beside it was removed (Kika, 18 Dec).
    private var githubRow: some View {
        let link = project.githubURL
        let shown = GitHubRepositoryURL.ownerAndRepo(from: link).map { "\($0.owner)/\($0.repo)" } ?? link
        let open = { if let url = WebLink.url(link) { NSWorkspace.shared.open(url) } }
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("GitHub:")
                .font(.system(size: 11, weight: .medium))
            Text(shown)
                .font(.system(size: 11))
                .foregroundStyle(ShelfTheme.link)
                .fixedSize(horizontal: false, vertical: true)
                .contentShape(Rectangle())
                .onTapGesture(perform: open)
                .help(link)
                .contextMenu {
                    Button("Open", action: open)
                    Button("Copy Link") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(link, forType: .string)
                    }
                }
        }
    }

    private func metadataRow(_ label: String, _ value: String, action: @escaping () -> Void = {}) -> some View {
        HStack(spacing: 6) {
            Text("\(label):")
                .font(.system(size: 11, weight: .medium))
            Text(value)
                .font(.system(size: 11))
                .foregroundStyle(ShelfTheme.link)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .contentShape(Rectangle())
        .help(value)
        // Left-click opens the link; right-click copies it.
        .onTapGesture(perform: action)
        .contextMenu {
            Button("Open") { action() }
            Button("Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(value, forType: .string)
            }
        }
    }

    private var cloneIsBehind: Bool {
        if case .updatesAvailable = cloneUpdateStatus { return true }
        return false
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            // 6 pt tighter than before: the first line under METADATA now
            // shares the sidebar's first row line (29 Nov);
            // every heading the same, so the sections stay alike.
            .padding(.bottom, 2)
    }

    private func removeLocalCloneOnly() {
        do {
            try CatalogCloneService.removeClone(project)
            cloneUpdateStatus = nil
            broadcastBehind(false)
        } catch {
            localCopyNotice = error.localizedDescription
        }
    }

    private func deleteProject() {
        guard CatalogBackupService.writeSnapshot(from: modelContext, reason: "Before removing \(project.name)") else {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Couldn't save a backup"
            alert.informativeText = "Nothing was removed. Check that the disk has free space, then try again."
            alert.addButton(withTitle: "OK")
            alert.runModal()
            return
        }
        modelContext.delete(project)
        // Not saved (CatalogSave said so): the repo stays, as on disk (review A22).
        guard CatalogSave.save(modelContext) else {
            modelContext.rollback()
            return
        }
        let left = (try? modelContext.fetchCount(FetchDescriptor<ToolProject>())) ?? 1
        if left == 0 {
            CatalogBackupService.noteProjectCount(old: 1, new: 0)
        }
        AppRefreshBus.emit(.catalogStateUpdated)
        onDelete?()
    }

    private func decodeStringArray(_ json: String) -> [String] {
        guard let data = json.data(using: .utf8),
              let values = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return values
    }
}

private struct InspectDetailLoader {
    /// Only the GitHub metadata row survives from what this used to gather —
    /// the rest fed the v2 Intelligence surfaces, which are gone.
    static func loadGitHubMetadata(githubURL: String, projectName: String) -> RepositoryMetadataRecord? {
        guard !githubURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        do {
            try IntelligenceDatabase.shared.initialize()
            guard let repository = CatalogIntelligenceStatusResolver.findRepository(
                githubURL: githubURL, projectName: projectName
            ) else { return nil }
            return try IntelligenceDatabase.shared.fetchMetadata(repositoryID: repository.id)
        } catch {
            return nil
        }
    }
}

struct EmptyInspectorView: View {
    var body: some View {
        VStack(spacing: 0) {
            AlignedSplitColumnHeader(trailingInset: ShelfLayout.inspectorToggleRoom - 4, sideInset: 20) {
                HStack {
                    Text("Inspector")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
            }

            ContentUnavailableView(
                "No Item Selected",
                systemImage: "doc.text.magnifyingglass",
                description: Text("Select a repo to see its details.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(ShelfTheme.paper)
    }
}

/// Collapsed "Why I saved this" note with inline editing. The text is on the
/// model as you type; leaving the field saves through CatalogSave, so a full
/// disk shows the same alert as every other save.
private struct PersonalNoteSection: View {
    @Bindable var project: ToolProject
    /// Open when it holds her words, folded when empty (review 18 Dec: the one
    /// part of a repo that is hers sat behind a click on every repo).
    @State private var isExpanded: Bool
    /// Typed since the last save: picking another repo while typing removes
    /// this view before the field loses focus, so it saves on the way out.
    @State private var isEdited = false
    @FocusState private var noteFocused: Bool

    init(project: ToolProject) {
        self.project = project
        _isExpanded = State(initialValue: !project.personalNote.isEmpty)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { isExpanded.toggle() }
            } label: {
                // The same heading as every section (10.5 semibold capitals),
                // the fold arrow at the end of the line (9b72, 18 Dec).
                HStack(spacing: 6) {
                    Text("Why I saved this")
                        .font(.system(size: 10.5, weight: .semibold))
                        .textCase(.uppercase)
                    if !isExpanded, !project.personalNote.isEmpty {
                        Image(systemName: "text.menu")
                            .font(.system(size: 10))
                            .help("Has a note")
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .foregroundStyle(.secondary)
                .padding(.bottom, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                TextEditor(text: $project.personalNote)
                    .focused($noteFocused)
                    .onChange(of: noteFocused) { _, focused in
                        guard !focused else { return }
                        saveNote()
                    }
                    .onChange(of: project.personalNote) { isEdited = true }
                    .onDisappear { if isEdited { saveNote() } }
                    .font(.system(size: 12))
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.never)
                    .frame(minHeight: 54)
                    .padding(6)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.primary.opacity(0.04))
                    )
                    .overlay(alignment: .topLeading) {
                        if project.personalNote.isEmpty {
                            Text("The reason you saved this — future you will thank you.")
                                .font(.system(size: 12))
                                .foregroundStyle(.tertiary)
                                .padding(.top, 12)
                                .padding(.leading, 11)
                                .allowsHitTesting(false)
                        }
                    }
            }
        }
    }

    private func saveNote() {
        guard let context = project.modelContext else { return }
        isEdited = false
        CatalogSave.save(context, "why you saved \(project.name)")
    }
}

/// A repo's shelf as the sidebar's own symbol and tint; the name is the help
/// text and the VoiceOver name.
struct ShelfMark: View {
    let status: ProjectStatus

    private var tint: Color {
        switch status {
        case .topShelf: SidebarItem.topShelf.sidebarTint ?? .secondary
        case .yardSale: SidebarItem.yardSale.sidebarTint ?? .secondary
        case .collector: .secondary
        }
    }

    var body: some View {
        Image(systemName: status.sfSymbol)
            .font(.system(size: ShelfLayout.rowIconSize, weight: .light))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(tint)
            .help(status.displayName)
            .accessibilityLabel(status.displayName)
    }
}
