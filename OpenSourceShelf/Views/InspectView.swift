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
    /// The repo the Edit sheet was opened for: it edits that repo even if
    /// another one is picked meanwhile (the panel is no longer rebuilt).
    @State private var editingProject: ToolProject?
    /// The pointer on the repo's name in the header (it opens GitHub).
    @State private var isOverName = false
    @ObservedObject private var cloneEdits = CloneEditsStore.shared
    /// The repo the Remove question asks about, fixed when it opens.
    @State private var deleteRequest: DeleteRequest?

    struct DeleteRequest {
        let project: ToolProject
        let name: String
        let isCloned: Bool
    }

    /// What the panel found out about one repo. One panel shows every repo
    /// (speed fix 2, 20 Dec), so this is kept per repo: GitHub info or a
    /// clone check that comes back after a switch lands on its own repo and
    /// never shows on the one picked since.
    struct Findings {
        var githubMetadata: RepositoryMetadataRecord?
        var cloneUpdateStatus: CatalogCloneService.UpdateStatus?
        var isCheckingUpdates = false
        var isPulling = false
        var isCloningLocalCopy = false
        var localCopyNotice: String?

        var isBusy: Bool { isCheckingUpdates || isPulling || isCloningLocalCopy }
    }
    @State private var findings = PerRepo(empty: Findings())

    private var githubMetadata: RepositoryMetadataRecord? { findings[project.id].githubMetadata }
    private var cloneUpdateStatus: CatalogCloneService.UpdateStatus? { findings[project.id].cloneUpdateStatus }
    private var isCheckingUpdates: Bool { findings[project.id].isCheckingUpdates }
    private var isPulling: Bool { findings[project.id].isPulling }
    private var isCloningLocalCopy: Bool { findings[project.id].isCloningLocalCopy }
    private var localCopyNotice: String? { findings[project.id].localCopyNotice }

    private var currentFolder: CatalogFolder? {
        guard let id = project.folderID else { return nil }
        return folders.first { $0.id == id }
    }

    private func loadGitHubMetadata() async {
        let id = project.id
        let githubURL = project.githubURL
        let projectName = project.name
        let metadata = await Task.detached(priority: .userInitiated) {
            InspectDetailLoader.loadGitHubMetadata(githubURL: githubURL, projectName: projectName)
        }.value
        guard !Task.isCancelled else { return }
        findings[id].githubMetadata = metadata
    }

    static let headerIconSize: CGFloat = 24

    private var githubPage: URL? { WebLink.url(project.githubURL) }

    private func openOnGitHub() {
        if let githubPage { NSWorkspace.shared.open(githubPage) }
    }

    /// The top of the scroll area: a newly picked repo opens there.
    private static let topAnchor = "inspectorTop"
    /// From a section heading to its first line, the same in every section
    /// (spacing pass, 20 Dec): space.label 10 under the heading's own 2, as
    /// METADATA had (its first line sits on the sidebar's first row line).
    static let headingGap: CGFloat = 10

    private var inspectorSettings: AppSettings {
        appSettingsQuery.first ?? AppSettings()
    }

    var body: some View {
        VStack(spacing: 0) {
            AlignedSplitColumnHeader(trailingInset: ShelfLayout.inspectorToggleRoom - 4, sideInset: 20) {
                // The icon one size step over the name's line (Kika, 21 Dec:
                // 28 read big beside a 15 pt name), 8 apart: the spacing scale.
                HStack(spacing: 8) {
                    ProjectIcon(project: project, size: Self.headerIconSize)

                    // The name opens the repo on GitHub (Kika, 21 Dec); the
                    // pointer on it turns it the link color, nothing moves.
                    Button(action: openOnGitHub) {
                        Text(project.name)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(isOverName && githubPage != nil ? ShelfTheme.link : ShelfTheme.text)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .buttonStyle(.plain)
                    .disabled(githubPage == nil)
                    .onHover { inside in
                        withAnimation(.easeOut(duration: inside ? 0.12 : 0.22)) { isOverName = inside }
                    }
                    .help(githubPage == nil ? project.name : "Open \(project.name) on GitHub")
                    .titlebarClickable(action: openOnGitHub)
                    .layoutPriority(1)

                    // The shelf as its sidebar icon, no pill and no words
                    // (Kika, 29 Nov: "use icon no text ... less noise").
                    // None for The Collector, the default, as in the list's
                    // Shelf column (Kika, 21 Dec: "cleaner").
                    if project.status != .collector {
                        ShelfMark(status: project.status)
                    }

                    Spacer(minLength: 0)
                }
            }

            ScrollViewReader { scroller in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    if let whyItFits {
                        whyItFitsSection(whyItFits)
                    }
                    metadataSection

                    if !project.longDescription.isEmpty {
                        InspectorRule()
                        VStack(alignment: .leading, spacing: Self.headingGap) {
                            sectionTitle("Description")
                            Text(GitHubText.clean(project.longDescription))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .lineSpacing(4)
                        }
                    }

                    // Render configurable inspector sections in user-defined order.
                    ForEach(inspectorSettings.inspectorSectionOrder) { section in
                        inspectorSectionContent(section)
                    }

                    // Local copy — clone the repo to disk. Always shown now; the
                    // richer v2 clone/fetch section that used to replace it is gone.
                    InspectorRule()
                    localCopySection

                    InspectorRule()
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
                            .help("Its code or its idea went into these projects of yours, with a thank-you line in their ACKNOWLEDGEMENTS.md.")
                        }
                        .padding(.top, 2)
                    }
                }
                .padding(20)
                // Each repo opens at the top, margin included, as when the
                // panel was new.
                .id(Self.topAnchor)
            }
            .quietScrollBars()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .onChange(of: project.id) { _, picked in
                scroller.scrollTo(Self.topAnchor, anchor: .top)
                // The last repo's answers go, unless something still runs
                // for it (a pull, a clone, a check): that lands on its own
                // repo. The repo now picked keeps what it has, so a clone that
                // failed while she looked at another one still says why.
                findings.keepOnly { id, found in found.isBusy || id == picked }
            }
            }

            // Edit and Delete in a foot like the list's, on the same line: they
            // were the last scroll row and got cut by the window's edge.
            // Delete sits alone at the right end.
            ColumnFoot(sideInset: 20) {
                Button(action: {
                    let shown = project
                    presentSheetAfterEndingTextEditing { editingProject = shown }
                }) {
                    Label("Edit", systemImage: "pencil")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Edit \(project.name)")

                // The one that takes it away stands alone, last (the manual).
                Spacer(minLength: 0)

                Button(role: .destructive, action: {
                    deleteRequest = DeleteRequest(project: project, name: project.name,
                                                  isCloned: CatalogCloneService.isCloned(project))
                }) {
                    Label("Delete", systemImage: "trash")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Delete \(project.name)")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // The question and its buttons act on the repo it was asked about,
        // whatever is picked meanwhile.
        .confirmationDialog("Remove \(deleteRequest?.name ?? project.name)?",
                            isPresented: Binding(get: { deleteRequest != nil },
                                                 set: { if !$0 { deleteRequest = nil } }),
                            presenting: deleteRequest) { request in
            // Most often only the clone is meant to go (Kika, 2026-10-03), so
            // offer that first when there is one.
            if request.isCloned {
                Button("Remove Local Clone Only") { removeLocalCloneOnly(request.project) }
            }
            Button("Remove from Catalog", role: .destructive) { deleteProject(request.project) }
            Button("Cancel", role: .cancel) {}
        } message: { request in
            Text(request.isCloned
                 ? "Remove Local Clone Only moves the cloned folder to the Trash and keeps the entry. Remove from Catalog takes the entry out (a backup is written first, so Restore from Backup can bring it back) and leaves the cloned folder on disk."
                 : "“\(request.name)” will be removed from your catalog. A backup is written first, so Restore from Backup can bring it back.")
        }
        .background(ShelfTheme.side)
        .sheet(item: $editingProject) { target in
            EditProjectSheet(project: target, isPresented: Binding(
                get: { editingProject != nil },
                set: { if !$0 { editingProject = nil } }))
        }
        // See presentSheetAfterEndingTextEditing: clear a wedged (claims-presented
        // but not-on-screen) Edit sheet so presentation recovers without a restart.
        .onReceive(NotificationCenter.default.publisher(for: .verifyWedgedSheets)) { _ in
            guard !NSApp.windows.contains(where: { $0.isVisible && $0.isSheet }) else { return }
            editingProject = nil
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
                InspectorRule()
                VStack(alignment: .leading, spacing: Self.headingGap) {
                    sectionTitle("Use Cases")
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(project.useCases, id: \.self) { useCase in
                            useCaseRow(useCase)
                        }
                    }
                }
            }

        case .tags:
            // Shown with no tags too: its + adds the first one (Kika, 21 Dec).
            if inspectorSettings.showInspectorTags {
                InspectorRule()
                VStack(alignment: .leading, spacing: Self.headingGap) {
                    sectionTitle("Tags")
                    // Made fresh for each repo, like the note section: a tag
                    // being typed only ever lands on the repo it was typed for.
                    TagChips(project: project)
                        .id(project.id)
                }
            }

        case .notes:
            if !project.notes.isEmpty, inspectorSettings.showInspectorNotes {
                InspectorRule()
                VStack(alignment: .leading, spacing: Self.headingGap) {
                    sectionTitle("Notes")
                    Text(project.notes)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineSpacing(4)
                }
            }

        case .personalNote:
            // Unlike other sections this renders even when empty — the collapsed
            // row is the only affordance for adding the note from the inspector.
            if inspectorSettings.showInspectorPersonalNote {
                InspectorRule()
                // Made fresh for each repo, as before speed fix 2: its text
                // box only ever writes to the repo it was made for, and it
                // saves on its way out when another repo is picked.
                PersonalNoteSection(project: project)
                    .id(project.id)
            }

        case .github:
            if shouldShowGitHubMetadataSection, inspectorSettings.showInspectorGitHub {
                InspectorRule()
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
            // 18 Dec). No category here (Kika, 21 Dec: a guess that can be
            // wrong is not a fact about the repo; the list row still shows it).
            let showsLicense = !project.license.isEmpty || hasGitHubURL
            let language = repoLanguage
            if !project.stars.isEmpty || showsLicense || !language.isEmpty {
                // Whole pieces wrap to a second line in a narrow panel, never
                // a word inside one ("Unclear / license", 21 Dec).
                FlowLayout(spacing: 6) {
                    if !project.stars.isEmpty {
                        HStack(spacing: 3) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 9))
                                // Gray, not yellow: the star is GitHub's count,
                                // not a mark of hers (Kika's pick, 60/30/10 pass, 20 Dec).
                                .foregroundStyle(.secondary)
                            Text(project.stars)
                                .font(.system(size: 11))
                        }
                    }
                    if showsLicense {
                        HStack(spacing: 6) {
                            if !project.stars.isEmpty {
                                Text("·").foregroundStyle(.secondary)
                            }
                            Text(LicenseGroup.displayName(for: project.license))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .help(project.license.isEmpty ? "GitHub found no license" : project.license)
                            LicenseInfoButton(license: project.license)
                        }
                    }
                    // GitHub's main language last (Kika, 21 Dec): "Swift".
                    if !language.isEmpty {
                        HStack(spacing: 6) {
                            if !project.stars.isEmpty || showsLicense {
                                Text("·").foregroundStyle(.secondary)
                            }
                            Text(language)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .help("GitHub's main language for this repo")
                        }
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
                    .mainButton()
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
            findings[project.id].cloneUpdateStatus = status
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
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Label("Updates available", systemImage: "arrow.down.circle")
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                        Button("Pull") { pullUpdates() }
                            .controlSize(.small)
                    }
                    // What a Pull would bring (21 Dec): its own view per repo
                    // and commit pair, so an answer never lands on another repo.
                    if let tips = CatalogCloneService.updateTips(for: project.id) {
                        UpstreamChangesList(githubURL: project.githubURL, local: tips.local, remote: tips.remote)
                            .id("\(project.id.uuidString)|\(tips.local)|\(tips.remote)")
                    }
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
        let id = project.id // the row may be deleted during the check
        findings[id].isCheckingUpdates = true
        let status = await CatalogCloneService.updateStatus(for: project)
        findings[id].cloneUpdateStatus = status
        findings[id].isCheckingUpdates = false
        // Keep the list row's "updates available" dot in sync with what we found.
        switch status {
        case .upToDate: broadcastBehind(false, id: id)
        case .updatesAvailable: broadcastBehind(true, id: id)
        case .error: break
        }
    }

    private func pullUpdates() {
        let id = project.id
        findings[id].isPulling = true
        Task {
            do {
                try await CatalogCloneService.pull(project)
                await MainActor.run {
                    findings[id].isPulling = false
                    findings[id].cloneUpdateStatus = .upToDate
                    broadcastBehind(false, id: id) // clear the orange row dot now that it's current
                    CloneEditsStore.shared.set(id, hasEdits: false)
                }
            } catch {
                await MainActor.run {
                    findings[id].isPulling = false
                    findings[id].cloneUpdateStatus = .error(error.localizedDescription)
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
        // Up or Down past a clone cancels this task: no ls-remote for a repo
        // already left behind (review 21 Dec).
        guard !Task.isCancelled, LiveProject.isAlive(project), cloneUpdateStatus == nil,
              !isCheckingUpdates else { return }
        if let known = CatalogCloneService.cachedUpdateStatus(for: id) {
            findings[id].cloneUpdateStatus = known
            return
        }
        await checkUpdates()
    }

    private func cloneLocalCopy() {
        guard CloneLicenseConfirm.allows(name: project.name, license: project.license) else { return }
        let id = project.id
        findings[id].isCloningLocalCopy = true
        findings[id].localCopyNotice = nil
        Task {
            do {
                _ = try await CatalogCloneService.clone(project)
                await MainActor.run {
                    findings[id].isCloningLocalCopy = false
                }
            } catch {
                await MainActor.run {
                    findings[id].isCloningLocalCopy = false
                    findings[id].localCopyNotice = error.localizedDescription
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

    /// GitHub's main language: from the GitHub info loaded for this repo, or
    /// at once from the facts the list's Language filter already holds.
    private var repoLanguage: String {
        if let loaded = githubMetadata?.primaryLanguage, !loaded.isEmpty { return loaded }
        return ListFilter.language(of: project, facts: ProjectFitsRunner.facts())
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

    /// The mark is centered on the first line of the text (Kika, 21 Dec: it
    /// sat low beside it), whatever the number of lines.
    private func useCaseRow(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            ZStack {
                Circle()
                    .fill(ShelfTheme.ink.opacity(0.06))
                    .frame(width: 16, height: 16)
                // Ink, not a second blue: the link color is for links (color check).
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(ShelfTheme.muted)
            }
            // Its middle on the middle of a 12 pt line's capitals (4.3 over
            // the baseline).
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4.3 }

            Text(text)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
        }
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

    private func removeLocalCloneOnly(_ target: ToolProject) {
        let id = target.id
        do {
            try CatalogCloneService.removeClone(target)
            findings[id].cloneUpdateStatus = nil
            broadcastBehind(false, id: id)
        } catch {
            findings[id].localCopyNotice = error.localizedDescription
        }
    }

    private func deleteProject(_ project: ToolProject) {
        deleteRequest = nil
        // Read before the delete: a deleted repo can't be read any more.
        let removesShown = project.id == self.project.id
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
        // The list's pick goes only when the repo on screen went.
        if removesShown { onDelete?() }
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
        .background(ShelfTheme.side)
    }
}

/// Collapsed "Why I saved this" note with inline editing. Return saves and
/// folds it, Shift-Return adds a line (Kika, 31 Dec). The text is on the model
/// as you type; Return, or leaving the field, saves through CatalogSave, so a
/// full disk shows the same alert as every other save.
private struct PersonalNoteSection: View {
    let project: ToolProject
    /// Open when it holds her words, folded when empty (review 18 Dec: the one
    /// part of a repo that is hers sat behind a click on every repo).
    @State private var isExpanded: Bool
    /// The note as last stored, here or somewhere else (Edit, a link from
    /// another app, Restore from Backup).
    @State private var saved: String
    /// Differs from `saved`: picking another repo while typing removes this
    /// view before the field loses focus, so it saves on the way out.
    @State private var isEdited = false
    @FocusState private var noteFocused: Bool

    init(project: ToolProject) {
        self.project = project
        _isExpanded = State(initialValue: !project.whySaved.isEmpty)
        _saved = State(initialValue: project.personalNote)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: InspectView.headingGap) {
            Button(action: toggle) {
                // The same heading as every section (10.5 semibold capitals),
                // the fold arrow at the end of the line (9b72, 18 Dec).
                HStack(spacing: 6) {
                    Text("Why I saved this")
                        .font(.system(size: 10.5, weight: .semibold))
                        .textCase(.uppercase)
                    if !isExpanded, !project.whySaved.isEmpty {
                        Image(systemName: ReshelfMarks.noteSymbol)
                            .font(.system(size: 10))
                            .help(project.whySaved)
                            .accessibilityLabel("Has a note")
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
                TextEditor(text: typedNote)
                    .tint(ShelfTheme.textBoxTint)
                    .focused($noteFocused)
                    .onKeyPress(keys: [.return, Self.keypadEnter], phases: .down, action: returnPressed)
                    .onChange(of: noteFocused) { _, focused in
                        guard !focused else { return }
                        saveNote()
                    }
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
                    .help("Return saves and closes. Shift-Return adds a line.")
            }
        }
        // Changed and stored somewhere else. Without this, her older words
        // typed back looked saved, and were not (review 31 Dec).
        .onChange(of: project.personalNote) { _, now in if !isEdited { saved = now } }
    }

    /// Only typing marks the note as edited, so a change from somewhere else
    /// is never taken for hers, nor hers for one that is stored.
    private var typedNote: Binding<String> {
        Binding(get: { project.personalNote }, set: { now in
            project.personalNote = now
            isEdited = now != saved
        })
    }

    private static let keypadEnter = KeyEquivalent("\u{3}")

    /// Opening an empty note puts the cursor in it, ready to type.
    private func toggle() {
        let opens = !isExpanded
        // Only line breaks (an older version kept them): opens as an empty box.
        if opens, project.whySaved.isEmpty, !project.personalNote.isEmpty {
            project.personalNote = ""
            isEdited = true
        }
        withAnimation(.easeInOut(duration: 0.15)) { isExpanded = opens }
        if opens, project.personalNote.isEmpty {
            DispatchQueue.main.async { noteFocused = true }
        }
    }

    private func returnPressed(_ press: KeyPress) -> KeyPress.Result {
        // Shift or Option adds a line, as in a chat box. A Return that picks a
        // word in an input method (Japanese, Chinese) belongs to that.
        guard press.modifiers.isDisjoint(with: [.shift, .option]),
              (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() != true
        else { return .ignored }
        // A failed save keeps the box open, with her words in it.
        if saveNote() {
            withAnimation(.easeInOut(duration: 0.15)) { isExpanded = false }
        }
        return .handled
    }

    /// True when the note is on disk. It is stored without the spaces and line
    /// breaks around it, so an erased note is an empty one.
    @discardableResult
    private func saveNote() -> Bool {
        guard LiveProject.isAlive(project), let context = project.modelContext else { return false }
        let note = project.whySaved
        if project.personalNote != note { project.personalNote = note }
        // Her words stay in the box when the save fails, still marked as
        // edited, so leaving the field tries again (review 21 Dec).
        if note != saved {
            guard CatalogSave.save(context, "why you saved \(project.name)") else { return false }
            saved = note
        }
        isEdited = false
        return true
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
        Group {
            if status == .collector {
                FindsJarIcon(size: ShelfLayout.rowIconSize)
            } else {
                Image(systemName: status.iconName)
                    .font(.system(size: ShelfLayout.rowIconSize, weight: .light))
                    .symbolRenderingMode(.hierarchical)
            }
        }
            .foregroundStyle(tint)
            .help(status.displayName)
            .accessibilityLabel(status.displayName)
    }
}

/// The line between two inspector sections (Design Ops, Inspector): open, on
/// the content's edges, in the column-line color, 14 over it and 14 to the
/// next heading's capitals under it (spacing pass, 20 Dec: they were 16 here
/// and 12 there, in the system's separator color).
private struct InspectorRule: View {
    /// A 10.5 pt semibold heading's frame starts 2.75 pt above its capitals.
    static let capitalsTop: CGFloat = 2.75

    var body: some View {
        ColumnHairline()
            .padding(.top, 14)
            .padding(.bottom, 14 - Self.capitalsTop)
    }
}

/// A repo's tags in the details panel (Kika, 21 Dec): a click shows every repo
/// with the tag, right-click removes it, and + adds one by hand. Refresh Info
/// never changes tags, so hers stay.
private struct TagChips: View {
    let project: ToolProject
    @Environment(\.modelContext) private var modelContext
    @State private var isAdding = false
    @State private var draft = ""
    @FocusState private var fieldFocused: Bool

    var body: some View {
        FlowLayout(spacing: 6) {
            // Each spelling once: Edit can store "swift, swift", and two chips
            // with one id draw wrongly (review 21 Dec).
            ForEach(Self.unique(project.tags), id: \.self) { tag in
                Button {
                    NotificationCenter.default.post(
                        name: .selectSidebarTag,
                        object: SidebarTagRanking.key(for: tag)
                    )
                } label: {
                    chip(Text(tag))
                }
                .buttonStyle(.plain)
                .help("Show every repo tagged \(tag)")
                .contextMenu {
                    Button("Remove Tag") { remove(tag) }
                }
            }
            if isAdding {
                TextField("New tag", text: $draft)
                    .tint(ShelfTheme.textBoxTint)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .frame(width: 96)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.06)))
                    .focused($fieldFocused)
                    .onAppear { DispatchQueue.main.async { fieldFocused = true } }
                    .onSubmit(add)
                    .onExitCommand(perform: close)
                    .onChange(of: fieldFocused) { _, focused in
                        if !focused { close() }
                    }
            } else {
                Button { isAdding = true } label: {
                    chip(Image(systemName: "plus").font(.system(size: 9, weight: .semibold)))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Add a tag")
                .accessibilityLabel("Add a tag")
            }
        }
    }

    private func chip<Label: View>(_ label: Label) -> some View {
        label
            .font(.system(size: 11))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.06)))
            .contentShape(Rectangle())
    }

    private static func unique(_ tags: [String]) -> [String] {
        var seen = Set<String>()
        return tags.filter { seen.insert($0).inserted }
    }

    /// Return: the tag goes on this repo, and the field stays open for the next.
    private func add() {
        defer { draft = "" }
        guard let next = TagNarrowing.adding(draft, to: project.tags) else { return }
        saveTags(next)
    }

    /// Escape, or a click elsewhere: a half-typed tag is dropped, never added.
    private func close() {
        draft = ""
        isAdding = false
    }

    private func remove(_ tag: String) {
        saveTags(TagNarrowing.removing(tag, from: project.tags))
    }

    /// A failed save (CatalogSave has said so) puts the tags back as they are
    /// on disk, so the chips, the counts and a relaunch agree (review 21 Dec).
    private func saveTags(_ tags: [String]) {
        let before = project.tags
        project.tags = tags
        if !CatalogSave.save(modelContext, "the tag") { project.tags = before }
    }
}

/// The newest commits on GitHub that the clone does not have yet
/// (`UpstreamChanges`), under "Updates available": what a Pull would bring.
private struct UpstreamChangesList: View {
    let githubURL: String
    let local: String
    let remote: String
    @State private var summary: UpstreamChanges.Summary?
    @State private var failure: String?

    init(githubURL: String, local: String, remote: String) {
        self.githubURL = githubURL
        self.local = local
        self.remote = remote
        // Asked already this session: shown at once, no request.
        _summary = State(initialValue: UpstreamChanges.cached(githubURL: githubURL, localSHA: local, remoteSHA: remote))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let summary {
                if !summary.changes.isEmpty {
                    // "Changelog" (Kika, 21 Dec: "New on GitHub" read as confusing).
                    Text("Changelog")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    ForEach(Array(summary.changes.enumerated()), id: \.offset) { _, change in
                        Text(change.title)
                            .font(.system(size: 11))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .help(Self.help(for: change))
                    }
                }
                Link(summary.hasMore ? "See all changes on GitHub" : "See the changes on GitHub",
                     destination: summary.compareURL)
                    .font(.system(size: 11))
                    .foregroundStyle(ShelfTheme.link)
            } else if let failure {
                Text("Couldn't read what changed: \(failure)")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Reading what changed…")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .task { await load() }
    }

    private func load() async {
        guard summary == nil else { return }
        // A repo only passed over with Up or Down asks GitHub nothing: the
        // limit without a token is 60 an hour (light review, 21 Dec).
        try? await Task.sleep(nanoseconds: 400_000_000)
        guard !Task.isCancelled else { return }
        do {
            if let found = try await UpstreamChanges.load(githubURL: githubURL, localSHA: local, remoteSHA: remote) {
                summary = found
            } else {
                failure = "GitHub's answer could not be read."
            }
        } catch {
            // Gone from the panel (another repo picked): say nothing.
            guard !Task.isCancelled else { return }
            failure = error.localizedDescription
        }
    }

    private static func help(for change: UpstreamChanges.Change) -> String {
        guard let date = change.date else { return change.title }
        return change.title + "\n" + date.formatted(date: .abbreviated, time: .shortened)
    }
}
