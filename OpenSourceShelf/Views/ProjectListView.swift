import SwiftUI
import SwiftData
import AppKit

struct ProjectListView: View {
    @Binding var listSelection: CatalogListSelection?
    @Binding var searchText: String
    @Binding var sidebarSelection: ShelfSelection?
    /// The column's left edge in the window, followed through the sidebar's
    /// slide, so the title clears the traffic lights when the sidebar is
    /// closed. Clamped to the room the window's
    /// buttons need (0...116): state changes only while the title moves, not
    /// on every pixel of a sidebar drag (review P1). Starts as with the
    /// sidebar open, the usual case, so the title does not jump at launch.
    @State private var columnMinX: CGFloat = ShelfLayout.trafficLightHeaderInset
    /// A row to scroll to once the (possibly new) list is on screen (review W1).
    @State private var pendingRevealID: UUID?
    /// The row Up or Down just selected: scrolled just into view.
    @State private var keyStepID: UUID?
    @State private var keyStepDelta = 1
    /// Where the selected row sits in the list's visible part. A plain class,
    /// so a scroll does not redraw the list.
    @State private var keyStepFrames = KeyStepFrames()
    /// The inspector is hidden, so its window button sits over this row's end.
    var needsInspectorToggleRoom: Bool = false
    var onQuickCapture: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ToolProject.name) private var allProjects: [ToolProject]
    @Query(sort: \CatalogFolder.sortIndex) private var folders: [CatalogFolder]
    @Query(sort: \MyRepo.sortIndex) private var myRepos: [MyRepo]
    @Query private var repoFits: [RepoFit]
    @ObservedObject private var fitsRunner = ProjectFitsRunner.shared
    @ObservedObject private var cloneEdits = CloneEditsStore.shared
    // Settings > Fits: read here so the list redraws when one changes.
    @AppStorage(FitFilters.sameLanguageKey) private var fitsSameLanguage = false
    @AppStorage(FitFilters.updatedKey) private var fitsUpdated = FitFilters.Updated.any.rawValue
    @AppStorage(FitFilters.hideStrongCopyleftKey) private var fitsHideCopyleft = false
    @AppStorage(FitFilters.hideArchivedKey) private var fitsHideArchived = false

    @AppStorage(FitScorer.limitKey) private var fitsLimit = FitScorer.defaultLimit

    private var mainFitSettings: FitSettings {
        FitSettings(filters: FitFilters(sameLanguage: fitsSameLanguage,
                                        updated: FitFilters.Updated(rawValue: fitsUpdated) ?? .any,
                                        hideStrongCopyleft: fitsHideCopyleft, hideArchived: fitsHideArchived),
                    limit: FitScorer.limitChoices.contains(fitsLimit) ? fitsLimit : FitScorer.defaultLimit)
    }

    @EnvironmentObject private var appRefreshStore: AppRefreshStore
    /// The search text the list actually filters on. Trails `searchText` by a
    /// 200ms debounce (pattern borrowed from Applite's InstalledView, which
    /// searches thousands of casks): the field echoes every keystroke, but the
    /// 494-row list rebuilds once per pause instead of once per character.
    /// Clearing skips the delay so escape-to-reset feels instant.
    @State private var debouncedSearchText: String = ""
    /// Transient one-line status under the list header — clone progress, shelf
    /// moves, failures.
    @State private var statusNotice: String?
    @State private var pendingDeleteProject: ToolProject?
    /// Non-nil while the New Folder prompt is up; holds what goes into it.
    @State private var newFolderTargets: [ToolProject]?
    @State private var newFolderName = ""
    /// Rows checked for a batch action. Separate from `listSelection`, which is
    /// "what the inspector is showing" — a single project, always. Keeping them
    /// separate means ⌘-clicking a second row doesn't blank the inspector.
    @State private var batchSelection: Set<UUID> = []
    /// Anchor for ⇧-click range selection: the last row clicked without ⇧.
    @State private var batchAnchor: UUID?
    @State private var pendingBatchRemoveClones: [ToolProject]?
    @State private var pendingBatchDelete: [ToolProject]?
    @State private var pendingRemoveCloneProject: ToolProject?
    @State private var cloningProjectIDs: Set<UUID> = []
    @State private var behindProjectIDs: Set<UUID> = []
    @State private var isCheckingCloneUpdates = false
    @State private var isPullingClones = false
    @State private var isRefreshingInfo = false
    /// Number of duplicate entries pending removal (drives the confirm dialog); nil = no dialog.
    @State private var pendingDuplicateRemoval: Int?
    /// Repos without a clear license about to go to Yard Sale; nil = no dialog.
    @State private var pendingUnlicensedMove: [ToolProject]?
    /// Repos Refresh Info got "not found" for, waiting on a yes before going
    /// to Yard Sale; nil = no dialog.
    @State private var pendingGoneMove: GoneRepos?

    struct GoneRepos {
        let ids: [UUID]
        let names: [String]
    }
    // One sort for every catalog list, kept across launches (Kika, 18 Dec).
    @AppStorage(CatalogSort.fieldKey) private var sortField: CatalogSort.Field = .added
    @AppStorage(CatalogSort.directionKey) private var sortDirection: CatalogSort.Direction = .standard
    // The Language filter next to Sort (round 3): one setting for every list.
    @AppStorage(ListFilter.languageKey) private var listLanguage = ""
    @AppStorage(ListFilter.uiOnlyKey) private var listUIOnly = false

    /// The last list worked out (`currentList`).
    @State private var listMemo = CatalogMemo<ListKey, ListOutcome>()
    /// Tags picked after the sidebar's tag, each narrowing the list further
    /// (Kika, 21 Dec). Cleared when the sidebar changes.
    @State private var narrowingTags: [TagNarrowing.Tag] = []
    /// Set when the first tag's x hands the sidebar to the next picked tag:
    /// that sidebar change keeps these instead of clearing them.
    @State private var carriedNarrowing: [TagNarrowing.Tag]?
    /// The picked tag's spelling (`tagName(for:)`).
    @State private var tagNameMemo = CatalogMemo<TagNameKey, String>()

    /// The GitHub metadata the Language filter reads: reloaded only after the
    /// store was written (the list's key holds `metadataRevision`).
    private var factsForList: [String: RepoFacts] {
        ProjectFitsRunner.facts()
    }

    private var listFilter: Binding<ListFilter> {
        Binding(get: { ListFilter(language: listLanguage, uiOnly: listUIOnly) },
                set: { listLanguage = $0.language; listUIOnly = $0.uiOnly })
    }

    private var catalogSort: CatalogSort {
        CatalogSort(field: sortField, direction: sortDirection)
    }
    /// Fits lists keep their own sort, Best Fit to start (Kika, 10 Nov: "make
    /// the sort by also in the fits. all tabs should look same").
    @AppStorage("reshelf.fitsSortOrder") private var fitsSortOrderRaw = CatalogSortOrder.bestFit.rawValue

    private var fitsSortOrder: CatalogSortOrder {
        CatalogSortOrder(rawValue: fitsSortOrderRaw) ?? .bestFit
    }

    var body: some View {
        // Filter + sort once per change, not once per click (`currentList`).
        let list = currentList
        let fits = list.fits
        let filter = listFilter.wrappedValue
        // The list before the Language filter: its languages fill the menu.
        let unfiltered = list.unfiltered
        let filtered = list.filtered
        let visibleProjects = filtered.visible
        let batchProjects = batchSelection.isEmpty
            ? []
            : visibleProjects.filter { batchSelection.contains($0.id) }
        VStack(spacing: 0) {
            AlignedSplitColumnHeader(
                // From where the column really is on screen, every frame of the
                // sidebar's slide: the title moves with the column and stops
                // beside the window's buttons (it jumped there in one step,
                // Kika, 29 Nov: "side bar closing bit glitchy").
                leadingInset: max(0, ShelfLayout.trafficLightHeaderInset - columnMinX),
                trailingInset: needsInspectorToggleRoom ? ShelfLayout.inspectorToggleRoom : 0
            ) {
                HStack(spacing: 8) {
                    if let fits {
                        // One of her repos: name, and how many fits from when.
                        VStack(alignment: .leading, spacing: 0) {
                            Text(fits.repo.displayName)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(ShelfTheme.text)
                                .lineLimit(1)
                            Text(fits.subtitle)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .help(fits.repo.fullName)
                    } else {
                        Text(listTitle)
                            .font(.system(size: 15, weight: .semibold))
                            // The ink at the text level, not full white
                            // (Kika, 29 Nov: "the titles here make more dimmed").
                            .foregroundStyle(ShelfTheme.text)
                    }
                    Spacer()
                    // The same Language and Sort buttons on every list; fits add Best Fit.
                    LanguageFilterMenu(filter: listFilter, languages: filtered.languages,
                                       uiCount: filtered.uiCount)
                    if fits == nil {
                        catalogSortMenu
                    } else {
                        sortMenu(selection: $fitsSortOrderRaw, options: CatalogSortOrder.fitsChoices,
                                 current: fitsSortOrder)
                    }
                    HeaderChromeButton(systemImage: "magnifyingglass", help: "Search (⌘K)") {
                        NotificationCenter.default.post(name: .openCommandPalette, object: nil)
                    }
                    if !searchText.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 10))
                            Text(searchText)
                                .font(.system(size: 11))
                                .lineLimit(1)
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 10))
                            }
                            .buttonStyle(.plain)
                            .titlebarClickable { searchText = "" }
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.primary.opacity(0.06))
                        )
                    }
                }
            }

            if fits == nil, let tagKey = sidebarSelection?.tagName {
                TagNarrowBar(picked: [TagNarrowing.Tag(key: tagKey, name: tagName(for: tagKey))] + narrowingTags,
                             suggestions: list.tagSuggestions,
                             onAdd: { narrowingTags.append($0) },
                             onRemove: removeTag,
                             onReset: resetTags)
            }

            if let statusNotice {
                HStack {
                    Text(statusNotice)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Dismiss") { self.statusNotice = nil }
                        .font(.system(size: 10))
                        .buttonStyle(.borderless)
                }
                // On the rows' 16 pt edge (spacing pass, 20 Dec: it sat at 12).
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color.primary.opacity(0.04))
            }

            if let fits, !fitsRunner.isRunning(fits.repo.id), !visibleProjects.isEmpty,
               let failure = fitsRunner.failure[fits.repo.id] {
                FitsFailureBanner(repoName: fits.repo.displayName, failure: failure) {
                    fitsRunner.clearFailure(fits.repo.id)
                }
            }

            Group {
                // A search with no hits says so, not "Nothing on your shelf fits".
                if let fits, (unfiltered.isEmpty && !fits.isSearching) || fitsRunner.isRunning(fits.repo.id) {
                    FitsEmptyState(
                        repo: fits.repo,
                        progress: fitsRunner.progress[fits.repo.id],
                        failure: fitsRunner.failure[fits.repo.id],
                        onFind: {
                            NotificationCenter.default.post(name: .findFitsAgain, object: fits.repo.id)
                        },
                        onCheckAll: {
                            NotificationCenter.default.post(name: .checkAllFitsAgain, object: fits.repo.id)
                        },
                        onStop: { fitsRunner.stop(fits.repo.id) })
                } else if visibleProjects.isEmpty, filter.isActive, !unfiltered.isEmpty {
                    filteredOutEmptyState(filter)
                } else if visibleProjects.isEmpty {
                    catalogListEmptyState
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(visibleProjects) { project in
                                    ProjectRowView(
                                        project: project,
                                        isSelected: listSelection?.projectID == project.id
                                            || batchSelection.contains(project.id),
                                        statusKey: project.statusRaw,
                                        isCloning: cloningProjectIDs.contains(project.id),
                                        isClonedLocally: CatalogCloneService.isCloned(project),
                                        isBehind: behindProjectIDs.contains(project.id),
                                        hasLocalEdits: cloneEdits.edited.contains(project.id),
                                        hasNoClearLicense: project.hasNoClearLicense,
                                        isNewFit: fits?.newIDs.contains(project.id) ?? false,
                                        showsShelf: fits != nil,
                                        likesUI: project.likesUI,
                                        reshelfedIn: fits.map { project.isUsed(in: $0.repo.displayName) ? $0.repo.displayName : "" }
                                            ?? project.usedIn.joined(separator: ", "),
                                        contentKey: ProjectRowView.contentKey(for: project),
                                        onSelect: { selectProject(project, modifiers: $0) }
                                    )
                                    .equatable()
                                    .onGeometryChange(for: CGRect?.self) { proxy in
                                        listSelection?.projectID == project.id
                                            ? proxy.frame(in: .named(KeyStepFrames.space)) : nil
                                    } action: { frame in
                                        if let frame { keyStepFrames.selected = (project.id, frame) }
                                    }
                                    .contextMenu {
                                        catalogContextMenu(for: project, batch: batchProjects)
                                    }
                                }
                            }
                            .padding(.top, 8)
                            .padding(.bottom, 4)
                            if let fits, !fits.madeRoom.isEmpty {
                                Divider().padding(.horizontal, 16)
                                MadeRoomRow(repoID: fits.repo.id, projects: fits.madeRoom, limit: fits.limit)
                            }
                        }
                        .quietScrollBars()
                        .coordinateSpace(name: KeyStepFrames.space)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                            keyStepFrames.viewport = $0
                        }
                        .background(ListArrowKeys { moveSelection(by: $0) })
                        .task(id: keyStepID) {
                            // Scroll only when the new row is off screen (or
                            // not drawn yet): to the edge it moved toward.
                            guard let id = keyStepID else { return }
                            try? await Task.sleep(nanoseconds: 30_000_000)
                            guard !keyStepFrames.shows(id) else { return }
                            proxy.scrollTo(id, anchor: keyStepDelta > 0 ? .bottom : .top)
                        }
                        // A jump from outside the list (a repo picked in Search,
                        // a capture that is already shelved): scrolled once this
                        // list is on screen, also when the jump rebuilt it.
                        .task(id: pendingRevealID) {
                            guard let id = pendingRevealID else { return }
                            try? await Task.sleep(nanoseconds: 60_000_000)
                            withAnimation(.easeInOut(duration: 0.25)) {
                                proxy.scrollTo(id, anchor: .center)
                            }
                            pendingRevealID = nil
                        }
                    }
                    // Each list opens at its top with fresh rows: a new sidebar
                    // section, a search, a Language filter (review W2). One
                    // scroll view used to keep its offset, so a short list
                    // opened deep inside the last long one (the blank, slow
                    // page, Kika 21 Nov).
                    .id("\(String(describing: sidebarSelection))|\(narrowingTags.map(\.key))|\(debouncedSearchText)|\(filter.title)")
                }
            }

            ColumnHairline(inset: 16)
            HStack {
                Text(filter.isActive
                     ? "\(visibleProjects.count) of \(unfiltered.count) · \(filter.title)"
                     : fits?.footer ?? "\(visibleProjects.count.formatted()) repo\(visibleProjects.count == 1 ? "" : "s")")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help(fits?.footer ?? "")
                Spacer()
                if !batchProjects.isEmpty {
                    Text("\(batchProjects.count) selected")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Menu("Actions") {
                        batchActionMenu(for: batchProjects)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    Button("Clear") { clearBatchSelection() }
                        .font(.system(size: 11))
                        .buttonStyle(.borderless)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: ShelfLayout.columnFootHeight)
        }
        .background(ShelfTheme.paper)
        .modifier(ListPlacement(columnMinX: $columnMinX, pendingRevealID: $pendingRevealID,
                                listSelection: $listSelection, firstVisibleID: visibleProjects.first?.id))
        .onAppear {
            IconFetcher.fetchAll(for: allProjects, in: modelContext)
        }
        .onChange(of: allProjects.count) { _, _ in
            IconFetcher.fetchAll(for: allProjects, in: modelContext)
        }
        .onChange(of: searchText) { _, _ in
            clearBatchSelection()
        }
        .task(id: searchText) {
            if searchText.isEmpty {
                debouncedSearchText = ""
                return
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard !Task.isCancelled else { return }
            debouncedSearchText = searchText
        }
        .onChange(of: sidebarSelection) { _, _ in
            clearBatchSelection()
            narrowingTags = carriedNarrowing ?? []
            carriedNarrowing = nil
        }
        // Rows the Language filter hides must not stay in a batch.
        .onChange(of: listLanguage) { _, _ in clearBatchSelection() }
        .onChange(of: listUIOnly) { _, _ in clearBatchSelection() }
        // A tag added or taken off the bar hides or shows rows too (review 21 Dec).
        .onChange(of: narrowingTags) { _, _ in clearBatchSelection() }
        .modifier(CatalogEventHandlers(
            onCheckCloneUpdates: { checkAllClonesForUpdates() },
            onPullCloneUpdates: { pullFlaggedClones() },
            onMoveSelectedToShelf: { note in moveSelectedToShelf(note.object as? String) },
            onCloneStatusKnown: { note in syncBehindBadge(note) },
            onRemoveDuplicates: { requestRemoveDuplicates() },
            onYardSaleUnlicensed: { requestYardSaleUnlicensed() },
            onRefreshRepoInfo: { note in refreshRepoInfo(note.object as? String) },
            onPullFolderClones: { note in
                if let id = note.object as? UUID { pullClones(inFolder: id) }
            },
            onStatusNotice: { note in
                if let message = note.object as? String, !message.isEmpty {
                    statusNotice = message
                }
            }
        ))
        .confirmationDialog(
            "Remove \(pendingBatchRemoveClones?.count ?? 0) local clones?",
            isPresented: Binding(
                get: { pendingBatchRemoveClones != nil },
                set: { if !$0 { pendingBatchRemoveClones = nil } }
            ),
            presenting: pendingBatchRemoveClones
        ) { targets in
            Button("Move \(targets.count) Clones to Trash", role: .destructive) {
                var moved = 0
                var reasons: [String] = []
                for project in targets {
                    if removeClone(for: project) {
                        moved += 1
                    } else if let reason = statusNotice {
                        reasons.append(reason)
                    }
                }
                if reasons.isEmpty {
                    statusNotice = "Moved \(moved) clone\(moved == 1 ? "" : "s") to the Trash."
                } else {
                    let head = moved == 0
                        ? "Couldn't move \(reasons.count) clone\(reasons.count == 1 ? "" : "s") to the Trash."
                        : "Moved \(moved) of \(targets.count) clones to the Trash."
                    statusNotice = head + " " + reasons.joined(separator: " ")
                }
                clearBatchSelection()
            }
            Button("Cancel", role: .cancel) {}
        } message: { targets in
            Text("\(targets.count) cloned folders move to the Trash — recoverable from there. The repos stay in your catalog and can be cloned again anytime.")
        }
        .confirmationDialog(
            "Remove \(pendingBatchDelete?.count ?? 0) repos from the catalog?",
            isPresented: Binding(
                get: { pendingBatchDelete != nil },
                set: { if !$0 { pendingBatchDelete = nil } }
            ),
            presenting: pendingBatchDelete
        ) { targets in
            Button("Remove \(targets.count) from Catalog", role: .destructive) {
                if deleteProjects(targets) {
                    statusNotice = "Removed \(targets.count) repos from the catalog. A backup was saved."
                    clearBatchSelection()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { targets in
            Text("This removes \(targets.count) entries from your shelf. A backup is written first, so Restore from Backup can bring them back. Cloned files on disk are left untouched.")
        }
        .alert("New Folder", isPresented: Binding(
            get: { newFolderTargets != nil },
            set: { if !$0 { newFolderTargets = nil } }
        )) {
            TextField("Name", text: $newFolderName)
            Button("Create") {
                if let targets = newFolderTargets,
                   let folder = CatalogFolderService.create(name: newFolderName, in: modelContext) {
                    assign(targets, to: folder)
                }
                newFolderTargets = nil
            }
            Button("Cancel", role: .cancel) { newFolderTargets = nil }
        } message: {
            Text("Group repos by what you got them for — a folder is a label, not a place on disk.")
        }
        .confirmationDialog(
            "Remove \(pendingDeleteProject?.name ?? "this repo")?",
            isPresented: Binding(
                get: { pendingDeleteProject != nil },
                set: { if !$0 { pendingDeleteProject = nil } }
            ),
            presenting: pendingDeleteProject
        ) { project in
            Button("Remove from Catalog", role: .destructive) {
                deleteProject(project)
            }
            Button("Cancel", role: .cancel) {}
        } message: { project in
            Text("“\(project.name)” will be removed from your catalog. A backup is written first, so Restore from Backup can bring it back. Cloned files on disk are left untouched.")
        }
        .confirmationDialog(
            "Remove the local clone of \(pendingRemoveCloneProject?.name ?? "this repo")?",
            isPresented: Binding(
                get: { pendingRemoveCloneProject != nil },
                set: { if !$0 { pendingRemoveCloneProject = nil } }
            ),
            presenting: pendingRemoveCloneProject
        ) { project in
            Button("Move Clone to Trash", role: .destructive) {
                removeClone(for: project)
            }
            Button("Cancel", role: .cancel) {}
        } message: { project in
            Text("The cloned folder is moved to the Trash — you can recover it from there. “\(project.name)” stays in your catalog and can be cloned again anytime.")
        }
        .confirmationDialog(
            "Remove duplicate repos?",
            isPresented: Binding(
                get: { pendingDuplicateRemoval != nil },
                set: { if !$0 { pendingDuplicateRemoval = nil } }
            ),
            presenting: pendingDuplicateRemoval
        ) { count in
            Button("Remove \(count) Duplicate\(count == 1 ? "" : "s")", role: .destructive) {
                performRemoveDuplicates()
            }
            Button("Cancel", role: .cancel) {}
        } message: { count in
            Text("\(count) duplicate entr\(count == 1 ? "y" : "ies") will be removed, keeping the best-filled copy of each repo. A backup is saved first, and cloned files are left untouched.")
        }
        .confirmationDialog(
            "Move \(pendingUnlicensedMove?.count ?? 0) repos without a license to Yard Sale?",
            isPresented: Binding(
                get: { pendingUnlicensedMove != nil },
                set: { if !$0 { pendingUnlicensedMove = nil } }
            ),
            presenting: pendingUnlicensedMove
        ) { targets in
            Button("Move \(targets.count) to Yard Sale") {
                performYardSaleUnlicensed(targets)
            }
            Button("Cancel", role: .cancel) {}
        } message: { targets in
            let topShelf = targets.filter { $0.status == .topShelf }.count
            Text("Includes \(topShelf) from Top Shelf. Nothing is deleted: they only change shelf, clones stay on disk, and a backup is saved first.")
        }
        .confirmationDialog(
            pendingGoneMove?.ids.count == 1
                ? "Move 1 repo GitHub can't find to Yard Sale?"
                : "Move \(pendingGoneMove?.ids.count ?? 0) repos GitHub can't find to Yard Sale?",
            isPresented: Binding(
                get: { pendingGoneMove != nil },
                set: { if !$0 { pendingGoneMove = nil } }
            ),
            presenting: pendingGoneMove
        ) { gone in
            Button("Move \(gone.ids.count) to Yard Sale") {
                performGoneReposMove(gone)
            }
            Button(gone.ids.count == 1 ? "Keep It Where It Is" : "Keep Them Where They Are", role: .cancel) {}
        } message: { gone in
            let names = gone.names.prefix(12).joined(separator: ", ")
            let more = gone.names.count > 12 ? ", and \(gone.names.count - 12) more" : ""
            Text("GitHub answered “not found” for: \(names)\(more). That also happens for private repos your token can't see, so keep \(gone.ids.count == 1 ? "it if it is" : "them if any is") yours or private. Nothing is deleted, and a backup is saved first.")
        }
    }

    /// A plain click selects one project and drops any batch selection. ⌘-click
    /// toggles a row into the batch; ⇧-click extends from the last plain click.
    /// The inspector keeps following `listSelection` throughout, so building a
    /// batch never costs you the detail view of what you last looked at.
    private func selectProject(_ project: ToolProject, modifiers: EventModifiers = []) {
        let state = CatalogBatchClick.apply(
            .init(batch: batchSelection, anchor: batchAnchor, selected: listSelection?.projectID),
            clicked: project.id,
            command: modifiers.contains(.command),
            shift: modifiers.contains(.shift),
            // Only a Shift-click reads the order: a plain click no longer
            // filters and sorts the whole list a second time (review C, M9).
            orderedIDs: CatalogBatchClick.needsOrder(command: modifiers.contains(.command),
                                                     shift: modifiers.contains(.shift))
                ? filteredProjects.map(\.id) : [])
        batchSelection = state.batch
        batchAnchor = state.anchor
        if let id = state.selected {
            listSelection = .project(id)
        }
        // A click in the list takes the keyboard from the sidebar (or a
        // field), so Up and Down then move through the list, as in Finder.
        NSApp.keyWindow?.makeFirstResponder(nil)
    }

    private func clearBatchSelection() {
        batchSelection.removeAll()
        batchAnchor = nil
    }

    /// Up or Down: select the row before or after, like a plain click (the
    /// batch is dropped), and scroll it into view.
    private func moveSelection(by delta: Int) -> Bool {
        let ids = filteredProjects.map(\.id)
        guard let next = CatalogBatchClick.step(from: listSelection?.projectID, by: delta, in: ids) else {
            return false
        }
        clearBatchSelection()
        batchAnchor = next
        listSelection = .project(next)
        keyStepDelta = delta
        keyStepID = next
        return true
    }

    /// The batch actions, shared by the footer menu and the row context menu so
    /// there is one definition of what a batch can do. Same shape as one
    /// repo's menu (round 3): the icon row, Folder, clones, Remove last.
    @ViewBuilder
    private func batchActionMenu(for projects: [ToolProject]) -> some View {
        markRow(for: projects)
        Divider()
        folderMenu(for: projects)

        let cloned = projects.filter { CatalogCloneService.isCloned($0) }
        if !cloned.isEmpty {
            Divider()
            Button("Remove \(cloned.count) Local Clone\(cloned.count == 1 ? "" : "s")") {
                pendingBatchRemoveClones = cloned
            }
        }

        Divider()
        Button("Remove \(projects.count) from Catalog") {
            pendingBatchDelete = projects
        }
    }

    @ViewBuilder
    private func catalogContextMenu(for project: ToolProject, batch: [ToolProject]) -> some View {
        // Right-clicking inside a batch acts on the batch; right-clicking outside
        // one acts on that row alone. Anything else would silently apply a
        // destructive action to rows the user wasn't pointing at.
        // `batch` is the selection in list order, with filtered-out rows excluded.
        if batchSelection.contains(project.id), batchSelection.count > 1 {
            batchActionMenu(for: batch)
        } else {
            singleProjectContextMenu(for: project)
        }
    }

    /// The menu's top row (round 3, Kika's pick A): the three
    /// shelves in their sidebar colors, the current one lit, then the UI mark.
    /// For a batch, a shelf is lit when every repo is on it.
    @ViewBuilder
    private func markRow(for projects: [ToolProject]) -> some View {
        ControlGroup {
            ForEach(ProjectStatus.allCases, id: \.self) { shelf in
                Toggle(isOn: Binding(
                    get: { !projects.isEmpty && projects.allSatisfy { $0.status == shelf } },
                    set: { _ in moveToShelf(projects, shelf) })) {
                    Label { Text(shelf.displayName) } icon: {
                        Image(nsImage: MenuIcon.image(shelf.sfSymbol, color: shelf.menuTint))
                    }
                }
                .help(projects.count == 1 ? shelf.displayName : "Move \(projects.count) to \(shelf.displayName)")
            }
            let allUI = !projects.isEmpty && projects.allSatisfy(\.likesUI)
            Toggle(isOn: Binding(get: { allUI }, set: { _ in setLikesUI(!allUI, for: projects) })) {
                Label { Text("UI") } icon: {
                    Image(nsImage: MenuIcon.image(ReshelfMarks.uiSymbol, color: NSColor(ReshelfMarks.uiTint)))
                }
            }
            .help(allUI ? "UI: you like its look (click to unmark)" : "UI: mark that you like its look")
        }
        .controlGroupStyle(.palette)
    }

    @ViewBuilder
    private func singleProjectContextMenu(for project: ToolProject) -> some View {
        markRow(for: [project])

        // A fit of one of her repos: whether that repo already used it, and
        // hide it from that list (it stays hidden through later runs; Show
        // Hidden Fits brings it back).
        if let repoID = sidebarSelection?.myRepoID,
           let repo = myRepos.first(where: { $0.id == repoID }) {
            Divider()
            let key = GitHubRepositoryURL.dedupKey(for: project.githubURL)
            let used = project.isUsed(in: repo.displayName)
            Toggle("Reshelfed in \(repo.displayName)", isOn: Binding(
                get: { used }, set: { setReshelfed($0, in: repo.displayName, for: project) }))
            if repoFits.contains(where: { $0.myRepoID == repoID && $0.repoKey == key && $0.isPinned }) {
                // Kept with Keep: Unpin lets it compete like any fit next run.
                Button("Unpin") {
                    ProjectFitsService.setPinned(false, repoKey: key, repoID: repoID, in: modelContext)
                }
            }
            Button("Hide from \(repo.displayName) Fits") {
                ProjectFitsService.setHidden(true, repoKey: key, repoID: repoID, in: modelContext)
                if listSelection?.projectID == project.id { listSelection = nil }
            }
        }

        // Link actions (open / copy) live on the links in the inspector, not here.
        // — Folders — a user-made grouping, orthogonal to shelf and category.
        Divider()
        folderMenu(for: [project])

        // — Local copy — clone the repo to disk (no AI / intelligence needed)
        if !project.githubURL.trimmingCharacters(in: .whitespaces).isEmpty {
            Divider()
            if CatalogCloneService.isCloned(project),
               let dest = CatalogCloneService.destination(for: project) {
                Button("Reveal Clone in Finder") {
                    CatalogCloneService.revealInFinder(dest)
                }
                Button("Remove Local Clone") {
                    pendingRemoveCloneProject = project
                }
            } else if cloningProjectIDs.contains(project.id) {
                Button("Cloning") {}.disabled(true)
            } else {
                // The license beside the clone in one short line (review L6;
                // Kika, 18 Dec: "MIT · fine to reuse", the full rule stays in
                // the inspector): the item's second line. Before macOS 27 a
                // menu item can drop the end of its second line (seen on
                // macOS 26), so there it is a grey item of its own.
                if #available(macOS 27, *) {
                    Button { cloneProject(project) } label: {
                        Text("Clone Repo")
                        Text(LicenseGroup.menuLine(for: project.license))
                    }
                } else {
                    Button("Clone Repo") { cloneProject(project) }
                    Button(LicenseGroup.menuLine(for: project.license)) {}.disabled(true)
                }
            }
        }

        // — Catalog — last and alone (it asks first).
        Divider()
        Button("Remove from Catalog") {
            pendingDeleteProject = project
        }
    }

    /// Folder, with the folder list inside (ticked where it is). Takes an
    /// array so the same menu serves a single row and a multi-row selection.
    @ViewBuilder
    private func folderMenu(for projects: [ToolProject]) -> some View {
        Menu("Folder") {
            ForEach(folders) { folder in
                Button {
                    assign(projects, to: folder)
                } label: {
                    // A checkmark when every project named is already in it,
                    // so the menu reads correctly for a mixed selection too.
                    if projects.allSatisfy({ $0.folderID == folder.id }) {
                        Label(folder.name, systemImage: "checkmark")
                    } else {
                        Text(folder.name)
                    }
                }
            }
            if !folders.isEmpty { Divider() }
            Button("New Folder") {
                newFolderTargets = projects
                newFolderName = ""
            }
            if projects.contains(where: { $0.folderID != nil }) {
                Divider()
                Button("Remove from Folder") {
                    assign(projects, to: nil)
                }
            }
        }
    }

    /// One repo moves without a backup (one click undoes it); a batch writes a
    /// labelled backup first, as before.
    private func moveToShelf(_ projects: [ToolProject], _ shelf: ProjectStatus) {
        let moving = projects.filter { $0.status != shelf }
        guard !moving.isEmpty else { return }
        if projects.count == 1 {
            setShelf(shelf, for: projects[0])
            return
        }
        let noun = moving.count == 1 ? "repo" : "repos"
        guard CatalogBackupService.writeSnapshot(
            allProjects, folders: folders,
            reason: "Before moving \(moving.count) \(noun) to \(shelf.displayName)") else {
            statusNotice = Self.backupFailedNotice
            return
        }
        for project in moving { project.status = shelf }
        // Not saved: back as on disk, and no "Moved" line (review 21 Dec).
        guard saveOrRollBack() else { return }
        statusNotice = "Moved \(moving.count) \(noun) to \(shelf.displayName). A backup was saved."
        clearBatchSelection()
    }

    private func setLikesUI(_ on: Bool, for projects: [ToolProject]) {
        let changing = projects.filter { $0.likesUI != on }
        guard !changing.isEmpty else { return }
        for project in changing { project.likesUI = on }
        guard saveOrRollBack() else { return }
        if projects.count > 1 {
            statusNotice = on ? "Marked UI on \(changing.count) repos." : "Took the UI mark off \(changing.count) repos."
        }
    }

    /// By hand, from a fits list: the fit was (or was not) used in that repo.
    private func setReshelfed(_ on: Bool, in repoName: String, for project: ToolProject) {
        if on {
            guard !project.isUsed(in: repoName) else { return }
            project.usedIn.append(repoName)
        } else {
            project.usedIn.removeAll { $0.caseInsensitiveCompare(repoName) == .orderedSame }
        }
        _ = saveOrRollBack()
    }

    private func assign(_ projects: [ToolProject], to folder: CatalogFolder?) {
        guard CatalogFolderService.assign(projects, to: folder, in: modelContext) else { return }
        let what = projects.count == 1 ? projects[0].name : "\(projects.count) repos"
        statusNotice = folder == nil
            ? "Removed \(what) from its folder."
            : "Added \(what) to \(folder!.name)."
    }

    @discardableResult
    private func setShelf(_ shelf: ProjectStatus, for project: ToolProject) -> Bool {
        project.status = shelf
        return saveOrRollBack()
    }

    /// Saves, or puts the catalog back as it is on disk when the save fails
    /// (CatalogSave has said so), so the list never shows a change that a
    /// relaunch would undo and no "Moved" or "Removed" line follows (review A22).
    private func saveOrRollBack() -> Bool {
        guard CatalogSave.save(modelContext) else {
            modelContext.rollback()
            statusNotice = nil
            return false
        }
        return true
    }

    /// ⌘T / ⌘Y / ⌘⇧G — move the batch rows the list shows, otherwise the
    /// repo the inspector is showing.
    private func moveSelectedToShelf(_ rawStatus: String?) {
        guard let rawStatus, let shelf = ProjectStatus(rawValue: rawStatus),
              !ShelfWindowChrome.hasOpenSheet, ShelfWindowChrome.catalogIsKey else { return }
        let visible = filteredProjects
        let targets = CatalogBatchClick.shelfMoveTargets(batch: batchSelection,
                                                         selected: listSelection?.projectID,
                                                         visibleIDs: visible.map(\.id))
        guard !targets.isEmpty else { return }
        let isBatch = !batchSelection.isEmpty && targets.allSatisfy(batchSelection.contains)
        if isBatch {
            let projects = visible.filter { targets.contains($0.id) }
            let moving = projects.filter { $0.status != shelf }
            guard !moving.isEmpty else {
                clearBatchSelection()
                return
            }
            let noun = moving.count == 1 ? "repo" : "repos"
            guard CatalogBackupService.writeSnapshot(
                allProjects, folders: folders,
                reason: "Before moving \(moving.count) \(noun) to \(shelf.displayName)") else {
                statusNotice = Self.backupFailedNotice
                return
            }
            for project in moving { project.status = shelf }
            guard saveOrRollBack() else { return }
            statusNotice = "Moved \(moving.count) \(noun) to \(shelf.displayName). A backup was saved."
            clearBatchSelection()
            selectRowAfterMove(visibleBefore: visible.map(\.id))
            return
        }
        guard let id = targets.first,
              let project = allProjects.first(where: { $0.id == id }) else { return }
        guard project.status != shelf else { return }
        guard setShelf(shelf, for: project) else { return }
        statusNotice = "Moved \(project.name) to \(shelf.displayName)."
        selectRowAfterMove(visibleBefore: visible.map(\.id))
    }

    /// A move that took the selected repo off this list selects the row that
    /// took its place, so the inspector and the next ⌘T / ⌘Y follow the list.
    private func selectRowAfterMove(visibleBefore: [UUID]) {
        let current = listSelection?.projectID
        let next = CatalogBatchClick.selectionAfterMove(selected: current, before: visibleBefore,
                                                        after: filteredProjects.map(\.id))
        guard next != current else { return }
        listSelection = next.map { .project($0) }
    }

    private func cloneProject(_ project: ToolProject) {
        guard CloneLicenseConfirm.allows(name: project.name, license: project.license) else { return }
        // The row can be deleted while git runs. Reading it after the await
        // is a fatal SwiftData error, so the status line keeps these copies.
        let id = project.id
        let name = project.name
        let licenseLine = LicenseGroup.cloneLine(for: project.license)
        cloningProjectIDs.insert(id)
        statusNotice = "Cloning \(name)…"
        Task {
            do {
                let dest = try await CatalogCloneService.clone(project)
                await MainActor.run {
                    cloningProjectIDs.remove(id)
                    statusNotice = "Cloned \(name) to \(dest.path). \(licenseLine)"
                }
            } catch {
                await MainActor.run {
                    cloningProjectIDs.remove(id)
                    statusNotice = "Clone failed: \(error.localizedDescription) \(licenseLine)"
                }
            }
        }
    }

    @discardableResult
    private func removeClone(for project: ToolProject) -> Bool {
        do {
            try CatalogCloneService.removeClone(project)
            behindProjectIDs.remove(project.id)
            statusNotice = "Moved the \(project.name) clone to the Trash."
            return true
        } catch {
            statusNotice = "Couldn't remove \(project.name): \(error.localizedDescription)"
            return false
        }
    }

    /// Checks every cloned repo against its upstream (cheap `ls-remote`, no fetch)
    /// and flags the ones that are behind with a dot on their row. On-demand only.
    private func checkAllClonesForUpdates() {
        guard !isCheckingCloneUpdates else { return }
        let cloned = allProjects.filter { CatalogCloneService.isCloned($0) }
        guard !cloned.isEmpty else {
            statusNotice = "No cloned repos to check."
            return
        }
        isCheckingCloneUpdates = true
        statusNotice = "Checking \(cloned.count) clone\(cloned.count == 1 ? "" : "s") for updates…"
        Task {
            var behind: Set<UUID> = []
            var unchecked: [String] = []
            var uncheckedReason = ""
            for project in cloned {
                // A row deleted during an earlier await is skipped, and the
                // id is read before awaiting (deleted models can't be read).
                guard LiveProject.isAlive(project) else { continue }
                let id = project.id, name = project.name
                let status = await CatalogCloneService.updateStatus(for: project)
                // The row can be removed during the ls-remote (up to 60 s):
                // check again before the local-edits pass reads it.
                // Local edits matter only where Pull will run: one git status for
                // a behind clone, not one per clone (build 41 review: 134
                // processes for 67 clones). Others keep their last answer.
                if CloneEditsStore.checksEdits(after: status), LiveProject.isAlive(project) {
                    await CloneEditsStore.shared.check(project)
                } else if status == .upToDate {
                    // Nothing for Pull to do: an old "local edits" mark would only mislead.
                    CloneEditsStore.shared.set(id, hasEdits: false)
                }
                switch status {
                case .updatesAvailable: behind.insert(id)
                case .error(let message): unchecked.append(name); uncheckedReason = message
                case .upToDate: break
                }
                announceCloneStatus(id, status)
            }
            await MainActor.run {
                behindProjectIDs = behind
                isCheckingCloneUpdates = false
                var parts: [String] = []
                if !behind.isEmpty {
                    parts.append("\(behind.count) clone\(behind.count == 1 ? " has" : "s have") updates available. Press ⌘U to pull all.")
                }
                // Offline, or git missing: every check errors. Never call
                // that "up to date".
                if !unchecked.isEmpty {
                    parts.append("Couldn't check \(unchecked.count) (\(Self.nameList(unchecked))). "
                                 + Self.uncheckedHint(uncheckedReason))
                }
                statusNotice = parts.isEmpty ? "All clones are up to date." : parts.joined(separator: " ")
            }
        }
    }

    /// Pulls only the clones currently flagged behind (by a prior ⌘⇧U check) — ⌘U.
    /// Each is synced to upstream; its row dot clears on success. Clones with local
    /// edits are skipped and reported, never clobbered.
    private func pullFlaggedClones() {
        guard !isPullingClones else { return }
        let flagged = allProjects.filter { behindProjectIDs.contains($0.id) }
        guard !flagged.isEmpty else {
            statusNotice = "No clones flagged — run Check Clones for Updates (⌘⇧U) first."
            return
        }
        isPullingClones = true
        statusNotice = "Pulling \(flagged.count) clone\(flagged.count == 1 ? "" : "s")…"
        Task {
            var updated = 0
            var skipped = 0
            var failed: [String] = []
            var pulledIDs: Set<UUID> = []
            for project in flagged {
                guard LiveProject.isAlive(project) else { continue }
                let id = project.id, name = project.name
                do {
                    try await CatalogCloneService.pull(project)
                    updated += 1
                    pulledIDs.insert(id)
                    announceCloneStatus(id, .upToDate)
                } catch let error as GitClientError {
                    if case .localChangesPresent = error {
                        skipped += 1
                        await MainActor.run { CloneEditsStore.shared.set(id, hasEdits: true) }
                    } else { failed.append(name) }
                } catch {
                    failed.append(name)
                }
            }
            await MainActor.run {
                behindProjectIDs.subtract(pulledIDs)
                isPullingClones = false
                statusNotice = pullSummary(updated: updated, skipped: skipped, failed: failed)
            }
        }
    }

    /// Folder right-click → Pull Repos: checks the folder's clones against
    /// upstream (read-only `ls-remote`), then pulls only the ones behind. Same
    /// safety as ⌘U — clones with local edits are skipped, never clobbered.
    private func pullClones(inFolder folderID: UUID) {
        guard !isPullingClones else { return }
        let name = folders.first { $0.id == folderID }?.name ?? "folder"
        let cloned = allProjects.filter { $0.folderID == folderID && CatalogCloneService.isCloned($0) }
        guard !cloned.isEmpty else {
            statusNotice = "Nothing cloned in \(name)."
            return
        }
        isPullingClones = true
        statusNotice = "Checking \(cloned.count) repo\(cloned.count == 1 ? "" : "s") in \(name)…"
        Task {
            var updated = 0
            var skipped = 0
            var failed: [String] = []
            var pulledIDs: Set<UUID> = []
            var unchecked: [String] = []
            var uncheckedReason = ""
            for project in cloned {
                guard LiveProject.isAlive(project) else { continue }
                let id = project.id, name = project.name
                let status = await CatalogCloneService.updateStatus(for: project)
                if case .error(let message) = status { unchecked.append(name); uncheckedReason = message }
                guard case .updatesAvailable = status, LiveProject.isAlive(project) else { continue }
                do {
                    try await CatalogCloneService.pull(project)
                    updated += 1
                    pulledIDs.insert(id)
                    announceCloneStatus(id, .upToDate)
                } catch let error as GitClientError {
                    if case .localChangesPresent = error {
                        skipped += 1
                        await MainActor.run { CloneEditsStore.shared.set(id, hasEdits: true) }
                    } else { failed.append(name) }
                } catch {
                    failed.append(name)
                }
            }
            await MainActor.run {
                behindProjectIDs.subtract(pulledIDs)
                isPullingClones = false
                let uncheckedNote = unchecked.isEmpty ? ""
                    : " Couldn't check \(unchecked.count) (\(Self.nameList(unchecked)))."
                if updated == 0 && skipped == 0 && failed.isEmpty {
                    statusNotice = unchecked.isEmpty
                        ? "\(name): all \(cloned.count) up to date."
                        : "\(name):" + uncheckedNote + " " + Self.uncheckedHint(uncheckedReason)
                } else {
                    statusNotice = "\(name): " + pullSummary(updated: updated, skipped: skipped, failed: failed) + uncheckedNote
                }
            }
        }
    }

    /// Tells the inspector (and the row dot) what a sweep found for one repo.
    private func announceCloneStatus(_ id: UUID, _ status: CatalogCloneService.UpdateStatus) {
        guard status == .upToDate || status == .updatesAvailable else { return }
        NotificationCenter.default.post(name: .cloneUpdateStatusKnown, object: id.uuidString,
                                        userInfo: ["behind": status == .updatesAvailable])
    }

    /// Why checks failed, for the status line: git's own plain message when
    /// git is missing, else the likely cause.
    static func uncheckedHint(_ reason: String) -> String {
        reason.contains("Command Line Tools") ? reason : "Are you online?"
    }

    /// "zotero, ripgrep, fd +2" for a status line.
    static func nameList(_ names: [String]) -> String {
        names.prefix(3).joined(separator: ", ") + (names.count > 3 ? " +\(names.count - 3)" : "")
    }

    /// One-line result for a Pull All run, e.g.
    /// "Updated 2 · 1 skipped (local changes) · 1 failed (zotero)".
    private func pullSummary(updated: Int, skipped: Int, failed: [String]) -> String {
        var parts: [String] = []
        if updated > 0 { parts.append("Updated \(updated)") }
        if skipped > 0 { parts.append("\(skipped) skipped (local changes)") }
        if !failed.isEmpty {
            let names = failed.prefix(3).joined(separator: ", ")
            let overflow = failed.count > 3 ? " +\(failed.count - 3)" : ""
            parts.append("\(failed.count) failed (\(names)\(overflow))")
        }
        return parts.isEmpty ? "Nothing to pull." : parts.joined(separator: " · ") + "."
    }

    /// Keep a row's "updates available" dot in sync with what the inspector found
    /// (e.g. clear it right after a pull, or set it when a check finds it behind).
    private func syncBehindBadge(_ note: Notification) {
        guard let idStr = note.object as? String, let id = UUID(uuidString: idStr) else { return }
        let behind = (note.userInfo?["behind"] as? Bool) ?? false
        if behind {
            behindProjectIDs.insert(id)
        } else {
            behindProjectIDs.remove(id)
        }
    }

    // MARK: - De-duplicate

    /// Groups of catalog entries that are the same repo (by normalized owner/repo).
    private func duplicateGroups() -> [[ToolProject]] {
        var groups: [String: [ToolProject]] = [:]
        for project in allProjects {
            guard GitHubRepositoryURL.ownerAndRepo(from: project.githubURL) != nil else { continue }
            let key = GitHubRepositoryURL.dedupKey(for: project.githubURL)
            guard !key.isEmpty else { continue }
            groups[key, default: []].append(project)
        }
        return groups.values.filter { $0.count > 1 }
    }

    /// Higher = keep. Prefers a higher shelf, then richer/edited data, then the
    /// original (earliest added) — so the copy you invested in survives.
    private func dedupKeepScore(_ p: ToolProject) -> Int {
        DuplicateMerge.keepScore(p)
    }

    private func mergeHandWrittenFields(from victim: ToolProject, into keeper: ToolProject) {
        DuplicateMerge.merge(from: victim, into: keeper)
    }

    private func requestRemoveDuplicates() {
        let victims = duplicateGroups().reduce(0) { $0 + ($1.count - 1) }
        if victims == 0 {
            statusNotice = "No duplicate repos found."
        } else {
            pendingDuplicateRemoval = victims
        }
    }

    private func performRemoveDuplicates() {
        let groups = duplicateGroups()
        guard !groups.isEmpty else { return }
        guard CatalogBackupService.writeSnapshot(allProjects, folders: folders,
                                                 reason: "Before Remove Duplicate Repos") else {
            statusNotice = Self.backupFailedNotice
            return
        }
        var removed = 0
        for group in groups {
            let ranked = group.sorted { a, b in
                let sa = dedupKeepScore(a), sb = dedupKeepScore(b)
                return sa == sb ? a.addedDate < b.addedDate : sa > sb
            }
            let keeper = ranked[0]
            for victim in ranked.dropFirst() {
                mergeHandWrittenFields(from: victim, into: keeper)
                if listSelection?.projectID == victim.id { listSelection = nil }
                modelContext.delete(victim)
                removed += 1
            }
        }
        guard saveOrRollBack() else { return }
        statusNotice = "Removed \(removed) duplicate\(removed == 1 ? "" : "s"). A backup was saved."
    }

    // MARK: - Refresh Repo Info

    /// Shelf → Refresh Info: re-reads GitHub facts for one shelf's repos that
    /// aren't cloned, with progress in the status line.
    private func refreshRepoInfo(_ shelfRaw: String?) {
        guard !isRefreshingInfo,
              let shelf = shelfRaw.flatMap(ProjectStatus.init(rawValue:)) else { return }
        let targets = RepoInfoRefreshService.candidates(on: shelf, in: allProjects)
        guard !targets.isEmpty else {
            statusNotice = RepoInfoRefreshService.noCandidateNotice(shelf: shelf, in: allProjects)
            return
        }
        isRefreshingInfo = true
        statusNotice = "Refreshing \(shelf.displayName)… 0 of \(targets.count)"
        Task { @MainActor in
            let result = await RepoInfoRefreshService.refresh(targets, context: modelContext) { done, total in
                statusNotice = "Refreshing \(shelf.displayName)… \(done) of \(total)"
            }
            isRefreshingInfo = false
            AppRefreshBus.emit(.catalogStateUpdated)
            statusNotice = refreshSummary(result, shelf: shelf)
            // Repos GitHub no longer has can go to Yard Sale (Kika, 2026-10-10),
            // but only after she says yes: a 404 also comes back for private
            // repos the token can't see (fine-grained or SSO-limited tokens).
            let gone = result.notFound.filter { $0.status != .yardSale }
            if !gone.isEmpty {
                pendingGoneMove = GoneRepos(ids: gone.map(\.id), names: gone.map(\.name))
            }
        }
    }

    /// The yes from the "not found" dialog: a labelled backup, then the move.
    /// Never deletes. Rows removed while the dialog was up are skipped.
    private func performGoneReposMove(_ gone: GoneRepos) {
        let ids = Set(gone.ids)
        let targets = allProjects.filter { ids.contains($0.id) && $0.status != .yardSale }
        guard !targets.isEmpty else { return }
        guard CatalogBackupService.writeSnapshot(allProjects, folders: folders,
                                                 reason: "Before moving \(targets.count) repo\(targets.count == 1 ? "" : "s") GitHub can't find to Yard Sale") else {
            statusNotice = Self.backupFailedNotice
            return
        }
        for project in targets { project.status = .yardSale }
        guard saveOrRollBack() else { return }
        AppRefreshBus.emit(.catalogStateUpdated)
        statusNotice = "Moved \(targets.count) repo\(targets.count == 1 ? "" : "s") GitHub can't find to Yard Sale. A backup was saved."
    }

    private func refreshSummary(_ result: RepoInfoRefreshService.Result,
                                shelf: ProjectStatus) -> String {
        var parts = ["Refreshed \(result.checked) \(shelf.displayName) repo\(result.checked == 1 ? "" : "s")"]
        parts.append("\(result.starsChanged) star count\(result.starsChanged == 1 ? "" : "s") and \(result.licensesChanged) license\(result.licensesChanged == 1 ? "" : "s") changed")
        if !result.notFound.isEmpty {
            let names = result.notFound.prefix(3).map(\.name).joined(separator: ", ")
            let more = result.notFound.count > 3 ? ", …" : ""
            parts.append("\(result.notFound.count) not found on GitHub (\(names)\(more))")
        }
        if result.failed > 0 { parts.append("\(result.failed) couldn't be read") }
        if let limit = result.rateLimitMessage { parts.append(limit) }
        return parts.joined(separator: ". ") + "."
    }

    // MARK: - Yard Sale for repos without a clear license

    private func requestYardSaleUnlicensed() {
        let targets = allProjects.filter { $0.status != .yardSale && $0.hasMissingLicense }
        if targets.isEmpty {
            statusNotice = "Every repo outside Yard Sale has a license."
        } else {
            pendingUnlicensedMove = targets
        }
    }

    private func performYardSaleUnlicensed(_ targets: [ToolProject]) {
        guard CatalogBackupService.writeSnapshot(allProjects, folders: folders,
                                                 reason: "Before moving \(targets.count) repo\(targets.count == 1 ? "" : "s") without a license to Yard Sale") else {
            statusNotice = Self.backupFailedNotice
            return
        }
        for project in targets { project.status = .yardSale }
        guard saveOrRollBack() else { return }
        AppRefreshBus.emit(.catalogStateUpdated)
        statusNotice = "Moved \(targets.count) repos without a license to Yard Sale. A backup was saved."
    }

    // MARK: - Context-menu action helpers

    private func deleteProject(_ project: ToolProject) {
        let name = project.name
        guard deleteProjects([project]) else { return }
        statusNotice = "Removed “\(name)” from the catalog. A backup was saved."
    }

    /// Shown when the safety backup could not be written. The change does not run.
    private static let backupFailedNotice =
        "Couldn't save a backup, so nothing was changed. Check that the disk has free space."

    /// One backup, then the deletes, then one save. `false` leaves the catalog as it was.
    @discardableResult
    private func deleteProjects(_ projects: [ToolProject]) -> Bool {
        let what = projects.count == 1 ? projects[0].name : "\(projects.count) repos"
        guard CatalogBackupService.writeSnapshot(allProjects, folders: folders,
                                                 reason: "Before removing \(what)") else {
            statusNotice = Self.backupFailedNotice
            return false
        }
        let previousCount = allProjects.count
        for project in projects {
            if listSelection?.projectID == project.id { listSelection = nil }
            modelContext.delete(project)
        }
        guard saveOrRollBack() else { return false }
        rememberEmptiedShelf(previousCount: previousCount)
        AppRefreshBus.emit(.catalogStateUpdated)
        return true
    }

    /// The count observer sets this too, but a quit in the same moment can
    /// land before that observer runs. The next launch would restore everything.
    private func rememberEmptiedShelf(previousCount: Int) {
        let left = (try? modelContext.fetchCount(FetchDescriptor<ToolProject>())) ?? previousCount
        if left == 0 {
            CatalogBackupService.noteProjectCount(old: max(previousCount, 1), new: 0)
        }
    }

    /// Set while one of her repos is picked in the sidebar.
    private var fitsModel: FitsListModel? {
        guard let id = sidebarSelection?.myRepoID,
              let repo = myRepos.first(where: { $0.id == id }) else { return nil }
        let settings = FitSettings.resolved(ownJSON: repo.fitSettingsJSON, main: mainFitSettings)
        return FitsListModel(repo: repo, fits: repoFits, allProjects: allProjects, search: debouncedSearchText,
                             filters: settings.filters, limit: settings.limit, facts: ProjectFitsRunner.facts())
    }

    /// What the list shows: sidebar, search (or a fits list), then the Language filter.
    private var filteredProjects: [ToolProject] {
        currentList.filtered.visible
    }

    /// Everything the list is worked out from. A click, Up or Down, a batch
    /// pick or a clone check changes none of it, so they reuse the last list
    /// (speed fix, 20 Dec: each click sorted all 1,155 repos again). Every
    /// change to a repo is a save, which `stamp` sees.
    private struct ListKey: Equatable {
        let stamp: CatalogStamp
        let sidebar: ShelfSelection?
        let search: String
        let sort: CatalogSort
        let fitsSort: String
        let filter: ListFilter
        let fitSettings: FitSettings
        /// `ProjectFitsRunner.metadataRevision`: the GitHub facts changed.
        let factsVersion: Int
        /// Tags picked after the sidebar's tag.
        let narrowing: [String]
        /// Saved fits and her repos: a fits list is worked out from them.
        let fitRows: Int
        let myRepoRows: Int
    }

    /// The list as last worked out: a fits list or the catalog, sorted, and
    /// what the Language filter lets through.
    private struct ListOutcome {
        let fits: FitsListModel?
        let unfiltered: [ToolProject]
        let filtered: ListFilter.Outcome
        /// What the tag bar offers next (a tag list only).
        let tagSuggestions: [TagNarrowing.Suggestion]
    }

    private var currentList: ListOutcome {
        let filter = listFilter.wrappedValue
        let key = ListKey(
            // A clone change (bus bump) works the list out once; the GitHub
            // facts are read again only when the store was written (review 21 Dec).
            stamp: CatalogStamp(saves: CatalogSave.revision, rows: allProjects.count,
                                refresh: appRefreshStore.catalogRevision),
            sidebar: sidebarSelection, search: debouncedSearchText, sort: catalogSort,
            fitsSort: fitsSortOrderRaw, filter: filter, fitSettings: mainFitSettings,
            factsVersion: ProjectFitsRunner.metadataRevision, narrowing: narrowingTags.map(\.key),
            fitRows: repoFits.count, myRepoRows: myRepos.count)
        return listMemo.value(for: key) {
            let fits = fitsModel
            let unfiltered = fits.map { fitsSortOrder.sorted($0.projects) } ?? sidebarAndSearchProjects
            let filtered = filter.evaluate(unfiltered, facts: factsForList)
            var suggestions: [TagNarrowing.Suggestion] = []
            if fits == nil, let tagKey = sidebarSelection?.tagName {
                suggestions = TagNarrowing.suggestions(filtered.visible.map(\.tags),
                                                       picked: [tagKey] + narrowingTags.map(\.key),
                                                       isUseful: SidebarTagRanking.isUseful)
            }
            return ListOutcome(fits: fits, unfiltered: unfiltered, filtered: filtered,
                               tagSuggestions: suggestions)
        }
    }

    private var sidebarAndSearchProjects: [ToolProject] {
        let bySidebar = applySidebarFilter(allProjects)
        let bySearch = debouncedSearchText.isEmpty
            ? bySidebar
            : bySidebar.filter { $0.matchesSearch(debouncedSearchText) }
        return catalogSort.sorted(bySearch)
    }

    /// The list has repos, but none in the picked language (or with the UI mark).
    private func filteredOutEmptyState(_ filter: ListFilter) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "chevron.left.forwardslash.chevron.right")
                .font(.system(size: 24))
                .foregroundStyle(.secondary.opacity(0.35))
            Text("No \(filter.title) repos here")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
            Button("Show All") { listFilter.wrappedValue = ListFilter() }
                .controlSize(.small)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 24)
    }

    /// The catalog list's Sort button: what to sort by, then which way, with
    /// the direction's words following the field (Kika, 18 Dec).
    private var catalogSortMenu: some View {
        let current = catalogSort
        return Menu {
            Picker("Sort by", selection: $sortField) {
                ForEach(CatalogSort.Field.allCases) { field in
                    Label(field.displayName, systemImage: field.icon).tag(field)
                }
            }
            .pickerStyle(.inline)
            Picker("Direction", selection: $sortDirection) {
                // Words only: "A to Z" with a down arrow read the wrong way
                // round (review 18 Dec).
                ForEach(CatalogSort.Direction.allCases) { direction in
                    Text(current.field.label(direction)).tag(direction)
                }
            }
            .pickerStyle(.inline)
        } label: {
            // The order in words when it is not the default, as the Language
            // button names its filter (review 18 Dec).
            SortMenuLabel(text: current.field == CatalogSort.standard.field
                          && current.direction == CatalogSort.standard.direction ? nil : current.summary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Sort: \(current.summary)")
        .accessibilityLabel("Sort: \(current.summary)")
        .titlebarClickable()
    }

    /// A fits list's Sort button (Best Fit first); its order is its own.
    private func sortMenu(selection: Binding<String>, options: [CatalogSortOrder],
                          current: CatalogSortOrder) -> some View {
        Menu {
            Picker("Sort by", selection: selection) {
                ForEach(options) { order in
                    Label(order.displayName, systemImage: order.icon).tag(order.rawValue)
                }
            }
            .pickerStyle(.inline)
        } label: {
            SortMenuLabel()
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Sort: \(current.displayName)")
        .accessibilityLabel("Sort: \(current.displayName)")
        .titlebarClickable()
    }

    /// What the list is showing. A folder selection names the folder; a folder
    /// that has since been deleted falls back rather than showing a stale name.
    private var listTitle: String {
        if let item = sidebarSelection?.builtinItem { return item.title }
        if let id = sidebarSelection?.folderID,
           let folder = folders.first(where: { $0.id == id }) {
            return folder.name
        }
        if let tag = sidebarSelection?.tagName {
            return "#\(tagName(for: tag))"
        }
        return "All Repos"
    }

    /// A tag key in its most used spelling on the shelf, as the sidebar shows
    /// it: the selection holds the spelling-free key ("menubar"), the title
    /// shows "menu-bar". Worked out once per change, not on every click
    /// (review 21 Dec: it walked the shelf's tags twice per redraw).
    private func tagName(for key: String) -> String {
        let memoKey = TagNameKey(saves: CatalogSave.revision, rows: allProjects.count, key: key)
        return tagNameMemo.value(for: memoKey) {
            SidebarTagRanking.tag(forKey: key, in: allProjects)?.name ?? key
        }
    }

    private struct TagNameKey: Equatable {
        let saves: Int
        let rows: Int
        let key: String
    }

    /// A picked tag's x: the others stay. The sidebar's own tag hands its
    /// place to the next picked one; the last one goes back to All Repos.
    private func removeTag(_ tag: TagNarrowing.Tag) {
        if let index = narrowingTags.firstIndex(of: tag) {
            narrowingTags.remove(at: index)
            return
        }
        guard let next = narrowingTags.first else {
            resetTags()
            return
        }
        // Set before the sidebar changes, so no pass sees the next tag twice
        // (review 21 Dec: a duplicate chip for one frame, the list worked out twice).
        let rest = Array(narrowingTags.dropFirst())
        narrowingTags = rest
        carriedNarrowing = rest
        sidebarSelection = .tag(next.key)
    }

    /// Reset: no tags, back to All Repos.
    private func resetTags() {
        narrowingTags = []
        sidebarSelection = .builtin(.allProjects)
    }

    private func applySidebarFilter(_ projects: [ToolProject]) -> [ToolProject] {
        if let id = sidebarSelection?.folderID {
            return projects.filter { $0.folderID == id }
        }
        if let tag = sidebarSelection?.tagName {
            // Every picked tag: the sidebar's, then the ones the bar added.
            let picked = [tag] + narrowingTags.map(\.key)
            return projects.filter { TagNarrowing.keeps($0.tags, picked: picked) }
        }
        guard let item = sidebarSelection?.builtinItem, item.isCatalogFilter else { return projects }
        return projects.filter { item.matchesCatalogFilter($0) }
    }

    private var catalogListEmptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: catalogEmptyStateIcon)
                .font(.system(size: 28))
                .foregroundStyle(.secondary.opacity(0.35))
            Text(catalogEmptyStateTitle)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
            Text(catalogEmptyStateMessage)
                .font(.system(size: 11))
                .foregroundStyle(.secondary.opacity(0.75))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 260)

            if catalogEmptyStateShowsCaptureActions {
                Button("Quick Capture") { onQuickCapture() }
                    .controlSize(.small)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 24)
    }

    private var catalogEmptyStateIcon: String {
        if !searchText.trimmingCharacters(in: .whitespaces).isEmpty { return "magnifyingglass" }
        if sidebarSelection != nil, sidebarSelection?.builtinItem?.isCatalogFilter != false {
            return "line.3.horizontal.decrease.circle"
        }
        return "tray"
    }

    private var catalogEmptyStateTitle: String {
        let trimmedSearch = searchText.trimmingCharacters(in: .whitespaces)
        if !trimmedSearch.isEmpty { return "No search results" }
        if let item = sidebarSelection?.builtinItem, item.isCatalogFilter {
            return "No repos in \(item.title)"
        }
        if sidebarSelection?.folderID != nil {
            return "This folder is empty"
        }
        // A tag whose last repo lost it (Remove Tag) is not an empty shelf (review 21 Dec).
        if let tag = sidebarSelection?.tagName {
            return narrowingTags.isEmpty ? "No repos tagged #\(tagName(for: tag))" : "No repos with all these tags"
        }
        return "Your shelf is empty"
    }

    private var catalogEmptyStateMessage: String {
        let trimmedSearch = searchText.trimmingCharacters(in: .whitespaces)
        if !trimmedSearch.isEmpty {
            return "Nothing matched \"\(trimmedSearch)\". Try a different name, tag, or paste a GitHub URL."
        }
        if sidebarSelection?.builtinItem?.isCatalogFilter == true {
            return "No repos match this filter yet. Capture more repos, or pick another sidebar filter."
        }
        if sidebarSelection?.folderID != nil {
            return "Nothing is in this folder yet. Right-click a repo and pick Folder."
        }
        if sidebarSelection?.tagName != nil {
            return "Take a tag off with its x, or press Reset."
        }
        return "Capture a GitHub repo to start building your personal open-source shelf."
    }

    private var catalogEmptyStateShowsCaptureActions: Bool {
        searchText.trimmingCharacters(in: .whitespaces).isEmpty
            && sidebarSelection?.builtinItem?.isCatalogFilter != true
            && sidebarSelection?.folderID == nil
            && sidebarSelection?.tagName == nil
            && allProjects.isEmpty
    }
}

struct ProjectRowView: View, Equatable {
    let project: ToolProject
    var isSelected: Bool = false
    /// Captured status value so `.equatable()` detects a shelf move (status changes
    /// but the project reference stays the same, so we can't read it live in `==`).
    var statusKey: String = ""
    var isCloning: Bool = false
    var isClonedLocally: Bool = false
    /// Local clone is behind its upstream (updates available to pull).
    var isBehind: Bool = false
    /// The clone has tracked edits, so Pull will skip it (known only after a
    /// check: selecting it, Check Clones for Updates, Pull).
    var hasLocalEdits: Bool = false
    var hasNoClearLicense: Bool = false
    /// A fit of one of her repos that was not in the run before.
    var isNewFit: Bool = false
    /// In a fits list the shelf is named on the row ("Top Shelf · macOS"):
    /// the list is ordered by fit, so there are no shelf headings.
    var showsShelf: Bool = false
    /// The UI mark (round 3).
    var likesUI: Bool = false
    /// Where its code went: in a fits list only that repo ("picked"),
    /// elsewhere all of them. Empty: not reshelfed.
    var reshelfedIn: String = ""
    /// Captured text and icon presence, for the same reason as `statusKey`: an
    /// edit or a fetched icon changes the project but not the reference.
    var contentKey: String = ""
    /// Carries the modifier keys held at click time so the list can tell a
    /// plain click from ⌘-click (toggle into batch) and ⇧-click (extend).
    var onSelect: ((EventModifiers) -> Void)?

    @Environment(\.modelContext) private var modelContext

    static func == (lhs: ProjectRowView, rhs: ProjectRowView) -> Bool {
        lhs.project.id == rhs.project.id
            && lhs.statusKey == rhs.statusKey
            && lhs.isCloning == rhs.isCloning
            && lhs.isClonedLocally == rhs.isClonedLocally
            && lhs.isBehind == rhs.isBehind
            && lhs.hasLocalEdits == rhs.hasLocalEdits
            && lhs.hasNoClearLicense == rhs.hasNoClearLicense
            && lhs.isNewFit == rhs.isNewFit
            && lhs.showsShelf == rhs.showsShelf
            && lhs.likesUI == rhs.likesUI
            && lhs.reshelfedIn == rhs.reshelfedIn
            && lhs.isSelected == rhs.isSelected
            && lhs.contentKey == rhs.contentKey
    }

    static func contentKey(for project: ToolProject) -> String {
        [project.name, project.shortDescription, project.category, project.license,
         project.iconData == nil ? "" : "icon"].joined(separator: "\u{1F}")
    }

    var body: some View {
        HStack(spacing: 10) {
            ProjectIcon(project: project)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(project.name)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    if !reshelfedIn.isEmpty {
                        ReshelfOwlMark(size: 12)
                            .foregroundStyle(.secondary)
                            .help("Reshelfed in \(reshelfedIn)")
                    }
                    if isNewFit {
                        Circle()
                            .fill(ShelfTheme.accent.opacity(0.7))
                            .frame(width: 6, height: 6)
                            .help("New since the run before")
                    }
                }
                Text(GitHubText.clean(project.shortDescription))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    // Cut to one line: the whole line on hover (review 18 Dec).
                    .help(GitHubText.clean(project.shortDescription))
                if let detail = detailLine {
                    Text(detail)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help(detail)
                }
            }

            Spacer(minLength: 8)

            // License, shelf and clone icons sit in fixed slots so they line up
            // down the list; whichever apply show side by side.
            HStack(spacing: 4) {
                licenseIcon
                    .frame(width: 16)
                uiIcon
                    .frame(width: 16)
                shelfIcon
                    .frame(width: 16)
                cloneIcon
                    .frame(width: 16)
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 16)
        .contentShape(Rectangle())
        .background(isSelected ? ShelfTheme.selection : Color.clear)
        .onTapGesture {
            // SwiftUI's tap gesture doesn't carry modifiers on macOS; read them
            // from the event that is still current when the handler runs.
            var modifiers: EventModifiers = []
            let flags = NSEvent.modifierFlags
            if flags.contains(.command) { modifiers.insert(.command) }
            if flags.contains(.shift) { modifiers.insert(.shift) }
            onSelect?(modifiers)
        }
    }

    /// Category, and in a fits list the shelf in front of it.
    private var detailLine: String? {
        // A GPL or AGPL fit says so (Kika, 11 Nov: can't ship in her App Store apps).
        let copyleft = showsShelf && FitFilters.isStrongCopyleft(project.license)
        let parts = (showsShelf ? [project.status.displayName] : []) + [project.category]
            + (copyleft ? ["\(project.license): not for App Store apps"] : [])
            + (hasLocalEdits ? ["local edits"] : [])
        let line = parts.filter { !$0.isEmpty }.joined(separator: " · ")
        return line.isEmpty ? nil : line
    }

    @ViewBuilder
    private var licenseIcon: some View {
        if hasNoClearLicense {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .help("No clear license. \(LicenseGroup.noClearLicense.rule)")
        } else {
            Color.clear.frame(height: 1)
        }
    }

    @ViewBuilder
    private var uiIcon: some View {
        if likesUI {
            Image(systemName: ReshelfMarks.uiSymbol)
                .font(.system(size: 11))
                // Gray in the row: its shape says it (Kika's pick, 60/30/10
                // pass, 20 Dec). The right-click menu keeps its colored icon.
                .foregroundStyle(.secondary)
                .help("UI: you like its look")
        } else {
            Color.clear.frame(height: 1)
        }
    }

    /// Top Shelf = books, Yard Sale = tag; The Collector (the default) shows nothing.
    /// Same symbols and tints as the sidebar's shelf rows.
    @ViewBuilder
    private var shelfIcon: some View {
        switch project.status {
        case .topShelf:
            Image(systemName: ProjectStatus.topShelf.sfSymbol)
                .font(.system(size: 11))
                .foregroundStyle(SidebarItem.topShelf.sidebarTint ?? .secondary)
                .help(ProjectStatus.topShelf.displayName)
        case .yardSale:
            Image(systemName: ProjectStatus.yardSale.sfSymbol)
                .font(.system(size: 11))
                .foregroundStyle(SidebarItem.yardSale.sidebarTint ?? .secondary)
                .help(ProjectStatus.yardSale.displayName)
        case .collector:
            Color.clear.frame(height: 1)
        }
    }

    @ViewBuilder
    private var cloneIcon: some View {
        if isCloning {
            ProgressView()
                .controlSize(.small)
                .scaleEffect(0.7)
                .help("Cloning…")
        } else if isClonedLocally {
            Image(systemName: SidebarItem.clonedSymbol)
                .font(.system(size: 12))
                .foregroundStyle(isBehind ? Color.orange : .secondary)
                .overlay(alignment: .topTrailing) {
                    if isBehind {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 5, height: 5)
                            .offset(x: 2, y: -2)
                    }
                }
                .help(isBehind ? "Updates available — pull to update" : "Cloned to disk")
        } else {
            Color.clear.frame(height: 1)
        }
    }
}

/// Bundles the catalog's notification `.onReceive` handlers into one modifier so
/// the main `body` modifier chain stays short enough for the type-checker.
private struct CatalogEventHandlers: ViewModifier {
    let onCheckCloneUpdates: () -> Void
    let onPullCloneUpdates: () -> Void
    let onMoveSelectedToShelf: (Notification) -> Void
    let onCloneStatusKnown: (Notification) -> Void
    let onRemoveDuplicates: () -> Void
    let onYardSaleUnlicensed: () -> Void
    let onRefreshRepoInfo: (Notification) -> Void
    let onPullFolderClones: (Notification) -> Void
    let onStatusNotice: (Notification) -> Void

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .checkCloneUpdates)) { _ in onCheckCloneUpdates() }
            .onReceive(NotificationCenter.default.publisher(for: .pullCloneUpdates)) { _ in onPullCloneUpdates() }
            .onReceive(NotificationCenter.default.publisher(for: .moveSelectedToShelf), perform: onMoveSelectedToShelf)
            .onReceive(NotificationCenter.default.publisher(for: .cloneUpdateStatusKnown), perform: onCloneStatusKnown)
            .onReceive(NotificationCenter.default.publisher(for: .removeDuplicateRepos)) { _ in onRemoveDuplicates() }
            .onReceive(NotificationCenter.default.publisher(for: .yardSaleUnlicensed)) { _ in onYardSaleUnlicensed() }
            .onReceive(NotificationCenter.default.publisher(for: .refreshRepoInfo), perform: onRefreshRepoInfo)
            .onReceive(NotificationCenter.default.publisher(for: .pullFolderClones), perform: onPullFolderClones)
            .onReceive(NotificationCenter.default.publisher(for: .catalogStatusNotice), perform: onStatusNotice)
    }
}

/// The Sort button's icon, with its own hover state.
private struct SortMenuLabel: View {
    var text: String? = nil
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 4) {
            HeaderMenuIconImage(systemImage: "arrow.up.arrow.down", isHovering: isHovering)
            if let text {
                Text(text)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ShelfTheme.ink.opacity(isHovering ? HeaderIconImage.hover : HeaderIconImage.rest))
                    .lineLimit(1)
                    .padding(.trailing, 6)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.primary.opacity(text == nil ? 0 : 0.06))
        )
        .contentShape(Rectangle())
        .headerIconHover($isHovering)
    }
}

/// Where the list sits and what it shows first, kept out of the list's long
/// view chain: the column's edge for the title (clamped, review P1), a row to
/// reveal once the list is on screen (review W1), and the first visible row
/// when nothing is selected (launch, a restore, a deleted row: review O6).
private struct ListPlacement: ViewModifier {
    @Binding var columnMinX: CGFloat
    @Binding var pendingRevealID: UUID?
    @Binding var listSelection: CatalogListSelection?
    let firstVisibleID: UUID?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) {
                min(max($0.frame(in: .global).minX, 0), ShelfLayout.trafficLightHeaderInset)
            } action: { columnMinX = $0 }
            // SwiftUI measures again only when the column changes size, not
            // when the split view just moves it: at launch the list is laid
            // out at x 0 before the sidebar pushes it right, and the title kept
            // the closed-sidebar inset until the window was resized (coordinator,
            // 30 Nov; also the full-screen leftover). AppKit reads the real edge.
            .background(ColumnEdgeReader { columnMinX = $0 })
            .onReceive(NotificationCenter.default.publisher(for: .revealProjectInList)) { note in
                pendingRevealID = note.object as? UUID
            }
            // Keyed on the empty selection too: deleting or hiding a row that
            // is not the first leaves the first row the same, and the inspector
            // stayed empty (review A13).
            .task(id: SelectionSeed(firstVisibleID: firstVisibleID, isEmpty: listSelection == nil)) {
                if let id = SelectionSeed.seed(current: listSelection, firstVisibleID: firstVisibleID) {
                    listSelection = .project(id)
                }
            }
    }
}

/// Reports the list column's left edge in window points, clamped like the
/// geometry reader, whenever the split view resizes its columns, the window
/// resizes or changes full screen, or the window updates after an event.
private struct ColumnEdgeReader: NSViewRepresentable {
    let report: (CGFloat) -> Void

    func makeNSView(context: Context) -> EdgeView { EdgeView(report: report) }
    func updateNSView(_ view: EdgeView, context: Context) { view.report = report }

    final class EdgeView: NSView {
        var report: (CGFloat) -> Void
        private var last: CGFloat = -1
        private var tokens: [NSObjectProtocol] = []

        init(report: @escaping (CGFloat) -> Void) {
            self.report = report
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            tokens.forEach(NotificationCenter.default.removeObserver)
            tokens = []
            guard let window else { return }
            let center = NotificationCenter.default
            let names: [(Notification.Name, AnyObject?)] = [
                (NSSplitView.didResizeSubviewsNotification, nil),
                (NSWindow.didResizeNotification, window),
                (NSWindow.didEnterFullScreenNotification, window),
                (NSWindow.didExitFullScreenNotification, window),
                (NSWindow.didUpdateNotification, window),
            ]
            for (name, object) in names {
                tokens.append(center.addObserver(forName: name, object: object, queue: .main) { [weak self] note in
                    if let split = note.object as? NSSplitView, split.window !== self?.window { return }
                    MainActor.assumeIsolated { self?.measure() }
                })
            }
            DispatchQueue.main.async { [weak self] in self?.measure() }
        }

        override func layout() {
            super.layout()
            measure()
        }

        private func measure() {
            guard window != nil else { return }
            let x = min(max(convert(bounds, to: nil).minX, 0), ShelfLayout.trafficLightHeaderInset)
            guard abs(x - last) > 0.25 else { return }
            last = x
            report(x)
        }

        deinit { tokens.forEach(NotificationCenter.default.removeObserver) }
    }
}

/// Up and Down arrows for the repo list (review 18 Dec): only in the catalog
/// window, with no sheet open and no text field, sidebar or other list
/// holding the keyboard, so they never steal a key from a field or the sidebar.
private struct ListArrowKeys: NSViewRepresentable {
    let onMove: (Int) -> Bool

    func makeNSView(context: Context) -> MonitorView {
        let view = MonitorView()
        view.onMove = onMove
        return view
    }

    func updateNSView(_ view: MonitorView, context: Context) {
        view.onMove = onMove
    }

    final class MonitorView: NSView {
        var onMove: ((Int) -> Bool)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let delta = self.delta(for: event) else { return event }
                return (self.onMove?(delta) ?? false) ? nil : event
            }
        }

        private func delta(for event: NSEvent) -> Int? {
            // Arrow keys carry the function and keypad flags themselves.
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                .subtracting([.function, .numericPad])
            guard mods.isEmpty,
                  let window, event.window === window,
                  window.attachedSheet == nil,
                  !(window.firstResponder is NSText),
                  !(window.firstResponder is NSTableView)
            else { return nil }
            switch event.keyCode {
            case 125: return 1    // Down
            case 126: return -1   // Up
            default: return nil
            }
        }

        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }
}

/// The selected row's place in the list's visible part, for Up and Down.
final class KeyStepFrames {
    static let space = "catalogList"
    var viewport: CGFloat = 0
    var selected: (id: UUID, frame: CGRect)?

    func shows(_ id: UUID) -> Bool {
        guard let selected, selected.id == id, viewport > 0 else { return false }
        return selected.frame.minY >= 0 && selected.frame.maxY <= viewport
    }
}

/// Under a tag list's title (Kika, 21 Dec): the picked tags, each with an x;
/// then the tags most common among the repos shown, a click each to keep only
/// the repos that also have it; then Reset.
private struct TagNarrowBar: View {
    let picked: [TagNarrowing.Tag]
    let suggestions: [TagNarrowing.Suggestion]
    let onAdd: (TagNarrowing.Tag) -> Void
    let onRemove: (TagNarrowing.Tag) -> Void
    let onReset: () -> Void

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(picked, id: \.key) { tag in
                Button { onRemove(tag) } label: {
                    HStack(spacing: 4) {
                        Text("#\(tag.name)")
                        Image(systemName: "xmark")
                            .font(.system(size: 8, weight: .semibold))
                    }
                    .font(.system(size: 11))
                    // The picked look of the sidebar's rows.
                    .foregroundStyle(ShelfTheme.selectedLabel)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 4).fill(ShelfTheme.accent.opacity(0.18)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Remove #\(tag.name)")
                .accessibilityLabel("Remove tag \(tag.name)")
            }
            ForEach(suggestions, id: \.tag.key) { suggestion in
                Button { onAdd(suggestion.tag) } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "plus")
                            .font(.system(size: 8, weight: .semibold))
                        Text(suggestion.tag.name)
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    // The same chip as the tags in the details panel.
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.06)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Keep only the \(suggestion.count) repos here also tagged #\(suggestion.tag.name)")
            }
            Button("Reset", action: onReset)
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .padding(.vertical, 3)
                .help("Clear the tags and show all repos")
        }
        // On the rows' 16 pt edge, 8 above and below (the spacing pass).
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
