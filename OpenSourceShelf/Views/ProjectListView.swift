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
    /// buttons need (0...146): state changes only while the title moves, not
    /// on every pixel of a sidebar drag (review P1). Starts as with the
    /// sidebar open, the usual case, so the title does not jump at launch.
    @State private var columnMinX: CGFloat = ShelfLayout.trafficLightHeaderInset
    /// A row to scroll to once the (possibly new) list is on screen (review W1).
    @State private var pendingRevealID: UUID?
    /// The AppKit table under the list, for that scroll. A plain class, so
    /// finding it does not redraw the list.
    @State private var tableHandle = ListTableHandle()
    /// Settings > Layout > List. A change makes a new table, and the list is
    /// rebuilt with it so the column titles keep their menu, click and arrow
    /// (review, 21 Dec).
    @AppStorage(ListColumnLayout.storageKey) private var listColumnsJSON = ""
    /// Bumped by a click on empty space, which changes neither selection: the
    /// table then lights the inspector's row again (review, 21 Dec).
    @State private var selectionEcho = 0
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
    /// One line in the list's foot (`ListStatusLine`): clone progress, shelf
    /// moves, failures. It sat over the table and pushed it down (Kika, 31 Dec).
    @State private var statusNotice: String?
    @State private var pendingDeleteProject: ToolProject?
    /// Non-nil while the New Folder prompt is up; holds what goes into it.
    @State private var newFolderTargets: [ToolProject]?
    @State private var newFolderName = ""
    /// Rows picked for a batch action (two or more). Separate from
    /// `listSelection`, which is "what the inspector is showing" — a single
    /// project, always. Keeping them separate means ⌘-clicking a second row
    /// doesn't blank the inspector.
    @State private var batchSelection: Set<UUID> = []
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
    @AppStorage(ListFilter.licenseKey) private var listLicense = ""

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
        Binding(get: { ListFilter(language: listLanguage, uiOnly: listUIOnly, license: listLicense) },
                set: { listLanguage = $0.language; listUIOnly = $0.uiOnly; listLicense = $0.license })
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
                    // Sort and the language filter are on the column titles'
                    // right-click menu, search beside the sidebar button
                    // (Kika's yes in Mocker, 21 Dec). A filter that is on
                    // shows here, as the search does.
                    if filter.isActive {
                        HeaderFilterChip(text: filter.title,
                                         icon: (filter.language.isEmpty && !filter.license.isEmpty
                                                ? ListColumn.license : .language).icon,
                                         count: "\(visibleProjects.count.formatted()) of \(unfiltered.count.formatted())",
                                         hint: filterHint(filter)) {
                            listFilter.wrappedValue = ListFilter()
                        }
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
                    VStack(spacing: 0) {
                        CatalogTable(
                            rows: list.rows,
                            selection: tableSelection,
                            cloningIDs: cloningProjectIDs,
                            behindIDs: behindProjectIDs,
                            editedIDs: cloneEdits.edited,
                            newFitIDs: fits?.newIDs ?? [],
                            echo: selectionEcho,
                            onCategory: { setCategory($0, picked: $1) },
                            menu: { catalogContextMenu(for: $0, in: visibleProjects) })
                        .quietScrollBars()
                        .onReceive(NotificationCenter.default.publisher(for: .scrollListToTop)) { _ in
                            tableHandle.scrollToTop()
                        }
                        .background(ListTableAnchor(handle: tableHandle, headerMenu: buildHeaderMenu,
                                                    headerClick: clickHeader,
                                                    sortIndicator: sortIndicator(fits: fits != nil)))
                        // A jump from outside the list (a repo picked in Search,
                        // a capture that is already shelved): scrolled once this
                        // list is on screen, also when the jump rebuilt it.
                        // The jump can rebuild the table (a search cleared),
                        // so it tries again until the new one is on screen.
                        .task(id: pendingRevealID) {
                            guard let id = pendingRevealID else { return }
                            for _ in 0..<10 {
                                try? await Task.sleep(nanoseconds: 60_000_000)
                                guard !Task.isCancelled else { return }
                                if let row = filteredProjects.firstIndex(where: { $0.id == id }),
                                   tableHandle.reveal(row: row) { break }
                            }
                            pendingRevealID = nil
                        }
                        // Each list opens at its top with fresh rows: a new sidebar
                        // section, a search, a Language filter (review W2; the
                        // blank, slow page, Kika 21 Nov), and a new sort: the
                        // table moving all 1,155 rows into a new order froze the
                        // window for a minute (21 Dec). The picked repo is
                        // scrolled back into view after a sort.
                        .id("\(String(describing: sidebarSelection))|\(narrowingTags.map(\.key))|\(debouncedSearchText)|\(filter.title)|\(catalogSort.summary)|\(fitsSortOrderRaw)|\(listColumnsJSON)")
                        if let fits, !fits.madeRoom.isEmpty {
                            ColumnHairline(inset: 16)
                            MadeRoomRow(repoID: fits.repo.id, projects: fits.madeRoom, limit: fits.limit)
                        }
                    }
                }
            }

            listFoot(fits: fits, isListEmpty: visibleProjects.isEmpty, batch: batchProjects)
        }
        .background(ShelfTheme.table)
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
        // Rows the Language, License or UI filter hides must not stay in a batch.
        .onChange(of: listFilter.wrappedValue) { _, _ in clearBatchSelection() }
        // A tag added or taken off the bar hides or shows rows too (review 21 Dec).
        .onChange(of: narrowingTags) { _, _ in clearBatchSelection() }
        .modifier(TableRebuildKeeping(
            sortKey: "\(catalogSort.summary)|\(fitsSortOrderRaw)|\(listColumnsJSON)",
            listSelection: listSelection,
            batchSelection: $batchSelection,
            pendingRevealID: $pendingRevealID))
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

    /// What the table highlights, and how its picks reach the inspector
    /// (one row) and the batch (two or more): `CatalogBatchClick`.
    private var tableSelection: Binding<Set<UUID>> {
        Binding(
            get: { CatalogBatchClick.highlighted(batch: batchSelection, selected: listSelection?.projectID) },
            set: { rows in
                let next = CatalogBatchClick.fromTable(
                    rows, batch: batchSelection, selected: listSelection?.projectID,
                    orderedIDs: rows.count > 1 ? filteredProjects.map(\.id) : [])
                if batchSelection != next.batch { batchSelection = next.batch }
                if let id = next.selected, id != listSelection?.projectID {
                    listSelection = .project(id)
                }
                if rows.isEmpty { selectionEcho &+= 1 }
            })
    }

    private func clearBatchSelection() {
        batchSelection.removeAll()
    }

    // MARK: - Column titles: sort and filter (Kika's yes in Mocker, 21 Dec)

    /// The orders a column sorts by: the catalog's field, or a fits list's order.
    private static func sortField(for column: ListColumn) -> CatalogSort.Field? {
        switch column {
        case .name: .name
        case .stars: .stars
        case .updated: .updated
        default: nil
        }
    }

    private static func fitsOrder(for field: CatalogSort.Field) -> CatalogSortOrder {
        switch field {
        case .added: .recentlyAdded
        case .updated: .lastUpdated
        case .name: .name
        case .stars: .stars
        }
    }

    /// The filter chip's hint: the titles whose menus change what is on (the
    /// Name title for a hidden column).
    private func filterHint(_ filter: ListFilter) -> String {
        let shown = shownColumns
        var titles: [String] = []
        for (column, on) in [(ListColumn.language, !filter.language.isEmpty || filter.uiOnly),
                             (.license, !filter.license.isEmpty)] where on {
            let title = shown.contains(column) ? column.title : ListColumn.name.title
            if !titles.contains(title) { titles.append(title) }
        }
        return titles.count > 1
            ? "Right-click the \(titles.joined(separator: " or ")) title to change it."
            : "Right-click the \(titles.first ?? ListColumn.language.title) title to change it."
    }

    /// The table's columns in order. Before macOS 14.4 a table cannot pick
    /// its columns, so it shows all of them.
    private var shownColumns: [ListColumn] {
        if #available(macOS 14.4, *) { return ListColumnLayout.decode(listColumnsJSON).visible }
        return ListColumn.allCases
    }

    /// A right-click on a column title: its sort where it has one, the
    /// language filter on Language, and on every title the orders that have
    /// no column (Recently Added; Best Fit in a fits list). The Name title,
    /// always shown, also has what a hidden column would (review, 21 Dec: a
    /// hidden Language left no way to filter), and a menu opened on no title
    /// (the keyboard, VoiceOver) has everything.
    private func buildHeaderMenu(_ index: Int, _ menu: NSMenu) {
        let columns = shownColumns
        let column = columns.indices.contains(index) ? columns[index] : nil
        var offers = column.map { [$0] } ?? ListColumn.allCases
        if column == .name { offers += ListColumn.allCases.filter { !columns.contains($0) } }
        let isFits = sidebarSelection?.myRepoID != nil
        if offers.contains(.language) {
            let list = currentList.filtered
            menu.addItem(.sectionHeader(title: "Show"))
            menu.addItem(ClosureMenuItem(title: "All Languages", on: listLanguage.isEmpty) { listLanguage = "" })
            for (name, count) in list.languages {
                menu.addItem(ClosureMenuItem(title: "\(name)  \(count)", on: listLanguage == name) { listLanguage = name })
            }
            menu.addItem(.separator())
            menu.addItem(ClosureMenuItem(title: "UI Only  \(list.uiCount)", on: listUIOnly) { listUIOnly.toggle() })
            menu.addItem(.separator())
        }
        // Like Language (Kika, 21 Dec): each license the list has, by the
        // name its column shows, with how many repos.
        if offers.contains(.license) {
            let list = currentList.filtered
            menu.addItem(.sectionHeader(title: "Show"))
            menu.addItem(ClosureMenuItem(title: "All Licenses", on: listLicense.isEmpty) { listLicense = "" })
            for (name, count) in list.licenses {
                menu.addItem(ClosureMenuItem(title: "\(name)  \(count)", on: listLicense == name) { listLicense = name })
            }
            menu.addItem(.separator())
        }
        for field in ListColumn.allCases.filter(offers.contains).compactMap(Self.sortField(for:)) {
            menu.addItem(.sectionHeader(title: "Sort by \(field.displayName)"))
            addSortItems(field, to: menu, isFits: isFits)
            menu.addItem(.separator())
        }
        if isFits {
            menu.addItem(ClosureMenuItem(title: "Best Fit", on: fitsSortOrder == .bestFit) {
                fitsSortOrderRaw = CatalogSortOrder.bestFit.rawValue
            })
        }
        menu.addItem(.sectionHeader(title: "Sort by \(CatalogSort.Field.added.displayName)"))
        addSortItems(.added, to: menu, isFits: isFits)
    }

    /// A field's two directions; a fits list's orders have one.
    private func addSortItems(_ field: CatalogSort.Field, to menu: NSMenu, isFits: Bool) {
        if isFits {
            let order = Self.fitsOrder(for: field)
            menu.addItem(ClosureMenuItem(title: field.label(.standard), on: fitsSortOrder == order) {
                fitsSortOrderRaw = order.rawValue
            })
            return
        }
        for direction in CatalogSort.Direction.allCases {
            let on = catalogSort.field == field && catalogSort.direction == direction
            menu.addItem(ClosureMenuItem(title: field.label(direction), on: on) {
                sortField = field
                sortDirection = direction
            })
        }
    }

    /// A click on Name, Stars or Updated sorts by it; again, the other way
    /// (a fits list's orders have one way).
    private func clickHeader(_ index: Int) {
        let columns = shownColumns
        guard columns.indices.contains(index), let field = Self.sortField(for: columns[index]) else { return }
        if sidebarSelection?.myRepoID != nil {
            fitsSortOrderRaw = Self.fitsOrder(for: field).rawValue
        } else if sortField == field {
            sortDirection = sortDirection == .standard ? .reversed : .standard
        } else {
            sortField = field
            sortDirection = .standard
        }
    }

    /// The column with the arrow, and whether it points up (A to Z, fewest,
    /// oldest first). None for Recently Added and Best Fit.
    private func sortIndicator(fits: Bool) -> ListTableHandle.Indicator? {
        let field: CatalogSort.Field
        var direction = CatalogSort.Direction.standard
        if fits {
            switch fitsSortOrder {
            case .name: field = .name
            case .stars: field = .stars
            case .lastUpdated: field = .updated
            default: return nil
            }
        } else {
            field = sortField
            direction = sortDirection
        }
        guard let index = shownColumns.firstIndex(where: { Self.sortField(for: $0) == field })
        else { return nil }
        // A to Z goes up; most stars and newest go down.
        let standardIsUp = field == .name
        return .init(column: index, ascending: direction == .standard ? standardIsUp : !standardIsUp)
    }

    /// The batch actions, shared by the footer menu and the row context menu so
    /// there is one definition of what a batch can do. Same shape as one
    /// repo's menu (round 3): the icon row, Folder, clones, Remove last.
    @ViewBuilder
    private func batchActionMenu(for projects: [ToolProject]) -> some View {
        markRow(for: projects)
        Divider()
        folderMenu(for: projects)
        Button("Refresh Info for \(projects.count) Repos") { refreshInfo(for: projects) }
            .disabled(isRefreshingInfo
                      || !projects.contains { !$0.githubURL.trimmingCharacters(in: .whitespaces).isEmpty })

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

    /// The table hands over the rows a right-click is for: the picked rows
    /// when it lands on one of them, else that row alone (the table's own
    /// rule), so a destructive action never reaches rows the user wasn't
    /// pointing at. In list order, rows a filter hides left out.
    @ViewBuilder
    private func catalogContextMenu(for ids: Set<UUID>, in visible: [ToolProject]) -> some View {
        let picked = visible.filter { ids.contains($0.id) }
        if picked.count > 1 {
            batchActionMenu(for: picked)
        } else if let project = picked.first {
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
                        Image(nsImage: MenuIcon.image(shelf.iconName, color: shelf.menuTint))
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
        if !project.githubURL.trimmingCharacters(in: .whitespaces).isEmpty {
            Button("Refresh Info") { refreshInfo(for: [project]) }
                .disabled(isRefreshingInfo)
        }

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

    /// A picked row's Category menu (Kika, 21 Dec): that repo, or the batch
    /// when the row is one of it. A batch writes a labelled backup first, as
    /// a batch shelf move does; one repo is one click to undo. The clone stays
    /// where it is on disk (the clone index finds it in any category folder).
    private func setCategory(_ category: String, picked id: UUID) {
        let visible = filteredProjects
        guard let project = visible.first(where: { $0.id == id }) else { return }
        let targets = batchSelection.count > 1 && batchSelection.contains(project.id)
            ? visible.filter { batchSelection.contains($0.id) }
            : [project]
        let changing = targets.filter { $0.category != category }
        guard !changing.isEmpty else { return }
        let noun = changing.count == 1 ? "repo" : "repos"
        let place = category.isEmpty ? "no category" : "the \(category) category"
        if targets.count > 1 {
            guard CatalogBackupService.writeSnapshot(
                allProjects, folders: folders,
                reason: "Before moving \(changing.count) \(noun) to \(place)") else {
                statusNotice = Self.backupFailedNotice
                return
            }
        }
        for target in changing { target.category = category }
        guard saveOrRollBack() else { return }
        if targets.count > 1 {
            statusNotice = "Moved \(changing.count) \(noun) to \(place). A backup was saved."
            clearBatchSelection()
        }
        // A category list loses the row: the next one takes its place.
        selectRowAfterMove(visibleBefore: visible.map(\.id))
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
                    // "~/reshelf/repos/…": short enough for the foot's one line.
                    let place = (dest.path as NSString).abbreviatingWithTildeInPath
                    statusNotice = "Cloned \(name) to \(place). \(licenseLine)"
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

    /// Right-click > Refresh Info (Kika, 21 Dec: a repo's star count was old
    /// and only a whole shelf could be refreshed): what GitHub owns, read
    /// again for the picked repos, cloned or not, its description included.
    private func refreshInfo(for projects: [ToolProject]) {
        guard !isRefreshingInfo else { return }
        let targets = projects.filter { !$0.githubURL.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !targets.isEmpty else {
            statusNotice = "No GitHub link to refresh."
            return
        }
        let oneName = targets.count == 1 ? targets[0].name : nil
        // Several repos: GitHub's descriptions replace the ones shown, so a
        // labelled backup first, as for every batch change (review, 21 Dec).
        if oneName == nil {
            guard CatalogBackupService.writeSnapshot(
                allProjects, folders: folders,
                reason: "Before refreshing \(targets.count) repos from GitHub") else {
                statusNotice = Self.backupFailedNotice
                return
            }
        }
        isRefreshingInfo = true
        statusNotice = oneName.map { "Refreshing \($0)…" } ?? "Refreshing \(targets.count) repos… 0 of \(targets.count)"
        Task { @MainActor in
            let result = await RepoInfoRefreshService.refresh(targets, context: modelContext,
                                                              replacingDescription: true) { done, total in
                if oneName == nil { statusNotice = "Refreshing \(total) repos… \(done) of \(total)" }
            }
            isRefreshingInfo = false
            AppRefreshBus.emit(.catalogStateUpdated)
            if let oneName, result.checked == 1 {
                statusNotice = Self.oneRefreshSummary(result, name: oneName)
            } else {
                statusNotice = refreshSummary(result, shelf: nil)
            }
            let gone = result.notFound.filter { $0.status != .yardSale }
            if !gone.isEmpty {
                pendingGoneMove = GoneRepos(ids: gone.map(\.id), names: gone.map(\.name))
            }
        }
    }

    /// "Refreshed reshelf from GitHub: new star count and description."
    static func oneRefreshSummary(_ result: RepoInfoRefreshService.Result, name: String) -> String {
        var changed: [String] = []
        if result.starsChanged > 0 { changed.append("star count") }
        if result.licensesChanged > 0 { changed.append("license") }
        if result.descriptionsChanged > 0 { changed.append("description") }
        guard !changed.isEmpty else { return "Refreshed \(name) from GitHub. Its stars, license and description are the same." }
        let list = changed.count == 1 ? changed[0]
            : changed.dropLast().joined(separator: ", ") + " and " + changed.last!
        return "Refreshed \(name) from GitHub: new \(list)."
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
                                shelf: ProjectStatus?) -> String {
        let shelfName = shelf.map { "\($0.displayName) " } ?? ""
        var parts = ["Refreshed \(result.checked) \(shelfName)repo\(result.checked == 1 ? "" : "s")"]
        parts.append("\(result.starsChanged) star count\(result.starsChanged == 1 ? "" : "s"), \(result.licensesChanged) license\(result.licensesChanged == 1 ? "" : "s") and \(result.descriptionsChanged) description\(result.descriptionsChanged == 1 ? "" : "s") changed")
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
        /// The table's rows: plain copies of `filtered.visible`, in its order.
        let rows: [RepoRow]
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
            let facts = factsForList
            let rows = filtered.visible.map { RepoRow($0, facts: facts, fitsRepoName: fits?.repo.displayName) }
            return ListOutcome(fits: fits, unfiltered: unfiltered, filtered: filtered, rows: rows,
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

    /// The foot: what just happened, and the batch's buttons. No count of the
    /// repos: the sidebar has it beside each row (Kika, 31 Dec). Always one
    /// line of `columnFootHeight`, also when empty, so nothing over it moves.
    private func listFoot(fits: FitsListModel?, isListEmpty: Bool, batch: [ToolProject]) -> some View {
        let failure = isListEmpty ? nil : fitsFailure(fits)
        return VStack(spacing: 0) {
            ColumnHairline(inset: 16)
            HStack(spacing: 0) {
                if batch.isEmpty {
                    footMessage(fits: fits, failure: failure, notes: fits?.footer ?? "")
                } else {
                    // A narrow list keeps the batch's buttons: the message goes.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            footMessage(fits: fits, failure: failure, notes: fits?.footer ?? "")
                                .frame(minWidth: 48, idealWidth: 48, maxWidth: .infinity, alignment: .leading)
                            batchButtons(batch)
                        }
                        HStack(spacing: 12) { batchButtons(batch) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .frame(height: ShelfLayout.columnFootHeight)
        }
        // A run that fails now is the news, not an older message. Opening a
        // list whose run failed before is not: it wiped a message she had not
        // read yet (review 31 Dec).
        .onChange(of: fitsRunner.failure) { before, now in
            guard let id = fits?.repo.id, let failed = now[id], failed != before[id] else { return }
            statusNotice = nil
        }
    }

    /// `notes`: a fits list's own line (new, hidden, left out), when nothing
    /// else has something to say.
    @ViewBuilder
    private func footMessage(fits: FitsListModel?, failure: String?, notes: String) -> some View {
        if let statusNotice {
            ListStatusLine(text: statusNotice) { self.statusNotice = nil }
        } else if let fits, let failure {
            ListStatusLine(text: failure, isWarning: true) { fitsRunner.clearFailure(fits.repo.id) }
        } else if !notes.isEmpty {
            Text(notes)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .help(notes)
        } else {
            Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func batchButtons(_ batch: [ToolProject]) -> some View {
        Text("\(batch.count) selected")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        Menu("Actions") {
            batchActionMenu(for: batch)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        Button("Clear") { clearBatchSelection() }
            .font(.system(size: 11))
            .buttonStyle(.borderless)
            .fixedSize()
    }

    /// Why the last run did not replace a fits list that is on screen (an
    /// empty list says it in its own middle).
    private func fitsFailure(_ fits: FitsListModel?) -> String? {
        guard let fits, !fitsRunner.isRunning(fits.repo.id),
              let failure = fitsRunner.failure[fits.repo.id] else { return nil }
        return "Couldn't find new fits for \(fits.repo.displayName): \(failure) The saved list is unchanged."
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

/// The repo list as a table (Kika, 21 Dec: "more suited to the app
/// concept"). One line a repo, rows shaded in turn. Tags live in the details
/// panel, not here. A picked row's category is a menu of the fixed list.
private struct CatalogTable<MenuContent: View>: View {
    /// Plain copies, not the models: a cell that reads a SwiftData model is
    /// watched for changes, and with every row scrolled in SwiftUI dropped
    /// and set up that watching again (most of the time a scroll took, 21 Dec).
    let rows: [RepoRow]
    @Binding var selection: Set<UUID>
    let cloningIDs: Set<UUID>
    let behindIDs: Set<UUID>
    /// Clones with tracked edits, so Pull skips them (known only after a check).
    let editedIDs: Set<UUID>
    /// Fits that were not in the run before.
    let newFitIDs: Set<UUID>
    /// Changes when the table should take the selection again (a click on
    /// empty space): a new value redraws the table.
    let echo: Int
    let onCategory: (String, UUID) -> Void
    @ViewBuilder let menu: (Set<UUID>) -> MenuContent

    /// Settings > Layout: which columns, in which order.
    @AppStorage(ListColumnLayout.storageKey) private var columnsJSON = ""

    var body: some View {
        if #available(macOS 14.4, *) {
            look(Table(rows, selection: $selection) {
                TableColumnForEach(ListColumnLayout.decode(columnsJSON).visible, id: \.self) { column in
                    TableColumn(header(column)) { row in cell(column, row) }
                        .width(min: column.width.min, ideal: column.width.ideal, max: column.width.max)
                }
            })
        } else {
            // Before 14.4 a table cannot pick its columns: all of them, in order.
            look(Table(rows, selection: $selection) {
                TableColumn(header(.name)) { row in cell(.name, row) }
                    .width(min: 140, ideal: 150)
                TableColumn(header(.shelf)) { row in cell(.shelf, row) }
                    .width(min: 34, ideal: 36, max: 48)
                TableColumn(header(.category)) { row in cell(.category, row) }
                    .width(min: 70, ideal: 86)
                TableColumn(header(.language)) { row in cell(.language, row) }
                    .width(min: 56, ideal: 70)
                TableColumn(header(.stars)) { row in cell(.stars, row) }
                    .width(min: 50, ideal: 60)
                TableColumn(header(.license)) { row in cell(.license, row) }
                    .width(min: 60, ideal: 80)
                TableColumn(header(.updated)) { row in cell(.updated, row) }
                    .width(min: 66, ideal: 78)
                TableColumn(header(.cloned)) { row in cell(.cloned, row) }
                    .width(min: 30, ideal: 34, max: 44)
            })
        }
    }

    /// Rows shaded in turn on the table's own color, the one the list's title
    /// row and foot use too (Kika, 21 Dec: "fit the database color"). The
    /// bordered style draws its column titles on a bar of their own, so rows
    /// do not show through them.
    private func look(_ table: some View) -> some View {
        table
            .contextMenu(forSelectionType: UUID.self) { ids in menu(ids) }
            .tableStyle(.bordered(alternatesRowBackgrounds: true))
            .font(.system(size: 12.5))
            .scrollContentBackground(.hidden)
            .background(ShelfTheme.table)
            // The bordered style draws a light line along the top of the
            // column titles, right under the list's own hairline: together
            // they read as a glow (Kika, 21 Dec). Covered in the table's color.
            .overlay(alignment: .top) {
                ShelfTheme.table
                    .frame(height: 1)
                    .allowsHitTesting(false)
            }
            // A new table for a new set of columns: a column taken away left
            // its title on the column after it (seen on macOS 27.2).
            .id(columnsJSON)
    }

    /// The Cloned row's icon as its title: the word does not fit.
    private func header(_ column: ListColumn) -> Text {
        column == .cloned ? Text(Image(systemName: SidebarItem.clonedSymbol)) : Text(column.title)
    }

    @ViewBuilder
    private func cell(_ column: ListColumn, _ row: RepoRow) -> some View {
        switch column {
        case .name: nameCell(row)
        case .shelf: shelfCell(row)
        case .category: categoryCell(row)
        case .language:
            Text(row.language)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        case .stars:
            Text(row.stars)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .trailing)
        case .license: licenseCell(row)
        case .updated:
            Text(row.updated)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        case .cloned: cloneCell(row)
        }
    }

    /// Icon and name, then the marks: the owl (Reshelfed), the brush (UI), the
    /// lines (she wrote why she saved it; her words on hover, 31 Dec), and a
    /// dot for a fit new since the run before. The description on hover.
    private func nameCell(_ row: RepoRow) -> some View {
        HStack(spacing: 6) {
            RepoIcon(id: row.id, data: row.iconData, size: 18)
                .padding(.trailing, 2)
            Text(row.name)
                .fontWeight(.medium)
                .lineLimit(1)
            if !row.reshelfedIn.isEmpty {
                ReshelfOwlMark(size: 11)
                    .foregroundStyle(.secondary)
                    .help("Reshelfed in \(row.reshelfedIn)")
            }
            if row.likesUI {
                Image(systemName: ReshelfMarks.uiSymbol)
                    .font(.system(size: 10))
                    // Gray in the list: its shape says it (60/30/10 pass,
                    // 20 Dec). The right-click menu keeps its colored icon.
                    .foregroundStyle(.secondary)
                    .help("UI: you like its look")
            }
            if !row.whySaved.isEmpty {
                Image(systemName: ReshelfMarks.noteSymbol)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .help("Why you saved it: \(row.whySaved)")
                    .accessibilityLabel("Has a note")
            }
            if newFitIDs.contains(row.id) {
                Circle()
                    .fill(ShelfTheme.accent.opacity(0.7))
                    .frame(width: 6, height: 6)
                    .help("New since the run before")
            }
        }
        .help(row.summary)
    }

    /// Top Shelf's sage star, Yard Sale's coral wave, nothing for The
    /// Collector: the sidebar's symbols and tints.
    @ViewBuilder
    private func shelfCell(_ row: RepoRow) -> some View {
        switch row.status {
        case .topShelf, .yardSale:
            let item: SidebarItem = row.status == .topShelf ? .topShelf : .yardSale
            Image(systemName: row.status.iconName)
                .font(.system(size: 11))
                .foregroundStyle(item.sidebarTint ?? .secondary)
                .frame(maxWidth: .infinity)
                .help(row.status.displayName)
        case .collector:
            Text("")
        }
    }

    /// Plain text; on a picked row a menu of the fixed categories, for the
    /// batch when the row is one of it.
    @ViewBuilder
    private func categoryCell(_ row: RepoRow) -> some View {
        if selection.contains(row.id) {
            let titles = SidebarItem.assignableCategoryTitles
            Menu {
                Picker("Category", selection: Binding(
                    get: { row.category },
                    set: { onCategory($0, row.id) })) {
                    // A stored name outside the list stays as it is until a
                    // pick changes it.
                    // None, as in the Edit sheet: a repo with no category has
                    // its tick, and a category can be taken off (review, 21 Dec).
                    Text("None").tag("")
                    if !row.category.isEmpty, !titles.contains(row.category) {
                        Text(row.category).tag(row.category)
                    }
                    Divider()
                    ForEach(titles, id: \.self) { title in
                        Text(title).tag(title)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                Text(row.category.isEmpty ? "None" : row.category)
            }
            .menuStyle(.borderlessButton)
            .help(selection.count > 1 ? "Change the category of the \(selection.count) picked repos"
                                      : "Change the category")
        } else {
            Text(row.category)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    /// The license by name, a triangle for no clear license, and its rule on
    /// hover. A GPL or AGPL fit says so (Kika, 11 Nov: can't ship in her App
    /// Store apps).
    private func licenseCell(_ row: RepoRow) -> some View {
        HStack(spacing: 4) {
            if row.noClearLicense {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 10))
            }
            Text(row.licenseText)
                .lineLimit(1)
        }
        .foregroundStyle(.secondary)
        .help(row.licenseRule)
    }

    /// Gray when cloned, orange with a dot when updates are waiting, a spinner
    /// while cloning.
    @ViewBuilder
    private func cloneCell(_ row: RepoRow) -> some View {
        if cloningIDs.contains(row.id) {
            ProgressView()
                .controlSize(.small)
                .scaleEffect(0.7)
                .frame(maxWidth: .infinity)
                .help("Cloning…")
        } else if CatalogCloneService.existingClone(githubURL: row.githubURL) != nil {
            let behind = behindIDs.contains(row.id)
            let edits = editedIDs.contains(row.id) ? " It has local edits, so Pull skips it." : ""
            Image(systemName: SidebarItem.clonedSymbol)
                .font(.system(size: 12))
                .foregroundStyle(behind ? Color.orange : .secondary)
                .overlay(alignment: .topTrailing) {
                    if behind {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 5, height: 5)
                            .offset(x: 2, y: -2)
                    }
                }
                .frame(maxWidth: .infinity)
                .help((behind ? "Updates available — pull to update." : "Cloned to disk.") + edits)
        } else {
            Text("")
        }
    }
}

/// One row of the repo table, copied from the model once per list change
/// (`currentList`), so drawing and scrolling never read SwiftData.
struct RepoRow: Identifiable {
    let id: UUID
    let name: String
    /// The description, cleaned: shown on hover over the name.
    let summary: String
    let iconData: Data?
    let status: ProjectStatus
    let category: String
    let language: String
    let stars: String
    let githubURL: String
    let noClearLicense: Bool
    /// The license by name; in a fits list a GPL or AGPL one says it is not
    /// for App Store apps (Kika, 11 Nov).
    let licenseText: String
    /// Its group's rule, on hover.
    let licenseRule: String
    /// Month and year: the whole date is in the inspector.
    let updated: String
    let likesUI: Bool
    /// Her "Why I Saved This" note, trimmed; empty is no note.
    let whySaved: String
    /// Where its code went: in a fits list only that repo, elsewhere all of them.
    let reshelfedIn: String

    init(_ project: ToolProject, facts: [String: RepoFacts], fitsRepoName: String?) {
        id = project.id
        name = project.name
        summary = GitHubText.clean(project.shortDescription)
        iconData = project.iconData
        status = project.status
        category = project.category
        language = ListFilter.language(of: project, facts: facts)
        stars = project.stars
        githubURL = project.githubURL
        noClearLicense = project.hasNoClearLicense
        let licenseName = LicenseGroup.displayName(for: project.license)
        licenseText = fitsRepoName != nil && FitFilters.isStrongCopyleft(project.license)
            ? "\(licenseName) · not for App Store apps" : licenseName
        licenseRule = LicenseGroup.menuLine(for: project.license)
        updated = project.lastUpdatedDate.map { $0.formatted(.dateTime.month(.abbreviated).year()) } ?? ""
        likesUI = project.likesUI
        whySaved = project.whySaved
        reshelfedIn = fitsRepoName.map { project.isUsed(in: $0) ? $0 : "" }
            ?? project.usedIn.joined(separator: ", ")
    }
}

/// What just happened or is going on (a clone, a move, a check), in the
/// list's foot. One line, cut at its end when there is no room;
/// the whole of it shows on hover.
private struct ListStatusLine: View {
    let text: String
    var isWarning = false
    let onDismiss: () -> Void
    @State private var isOverClose = false
    @Environment(\.colorSchemeContrast) private var contrast

    /// Git's errors run over several lines: one line here, as they came on hover.
    private var oneLine: String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    var body: some View {
        HStack(spacing: 4) {
            if isWarning {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
            }
            Text(oneLine)
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(text)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(ShelfTheme.ink.opacity(
                        ShelfTheme.iconAlpha(hovering: isOverClose, high: contrast == .increased)))
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { inside in
                withAnimation(.easeOut(duration: inside ? 0.12 : 0.22)) { isOverClose = inside }
            }
            .help("Dismiss")
            .accessibilityLabel("Dismiss")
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

/// An active language or UI filter in the list's title row, with an x that
/// clears it: the search chip's look.
private struct HeaderFilterChip: View {
    let text: String
    /// The filter's column icon: Language, or License when only it is on.
    let icon: String
    /// How many of the list's repos it shows, on hover.
    let count: String
    /// Where the filter is changed.
    let hint: String
    let onClear: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9))
            Text(text)
                .font(.system(size: 11))
                .lineLimit(1)
            Button(action: onClear) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 10))
            }
            .buttonStyle(.plain)
            .help("Show all repos")
            .accessibilityLabel("Clear the filter")
            .titlebarClickable(action: onClear)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.06)))
        .help("Showing \(text): \(count). \(hint)")
    }
}

/// A menu item that runs a closure, ticked when `on`.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, on: Bool = false, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
        state = on ? .on : .off
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func fire() { handler() }
}

/// Kept out of the list's long view chain: what follows a new table and a
/// pick from outside it.
private struct TableRebuildKeeping: ViewModifier {
    /// The sort and the column layout: each change makes a new table, which
    /// opens at its top, so the picked repo is scrolled back into view.
    let sortKey: String
    let listSelection: CatalogListSelection?
    @Binding var batchSelection: Set<UUID>
    @Binding var pendingRevealID: UUID?

    func body(content: Content) -> some View {
        content
            .onChange(of: sortKey) { _, _ in pendingRevealID = listSelection?.projectID }
            // A repo picked from outside the table (Search, a capture already
            // on the shelf) while a batch is picked: the batch goes, so the
            // repo shown is the one lit and ⌘T moves it (review, 21 Dec). The
            // table never picks a row outside its batch.
            .onChange(of: listSelection) { _, new in
                if let id = new?.projectID, !batchSelection.isEmpty, !batchSelection.contains(id) {
                    batchSelection.removeAll()
                }
            }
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

/// The AppKit table under the list's SwiftUI Table, found from a view laid
/// out behind it: a jump from Search scrolls its row into view and gives the
/// table the keyboard, so Up and Down go on from there.
final class ListTableHandle: NSObject, NSMenuDelegate {
    fileprivate weak var anchor: NSView?

    /// The sorted column's arrow.
    struct Indicator: Equatable {
        let column: Int
        let ascending: Bool
    }

    var headerMenuBuilder: ((Int, NSMenu) -> Void)?
    var headerClick: ((Int) -> Void)?
    private var indicator: Indicator?
    private lazy var headerMenu: NSMenu = {
        let menu = NSMenu()
        menu.delegate = self
        return menu
    }()
    private lazy var headerClickRecognizer = NSClickGestureRecognizer(target: self, action: #selector(headerClicked(_:)))

    /// The right-click menu of the column title under the pointer. Opened
    /// another way (the keyboard, VoiceOver) the pointer can be anywhere: then
    /// on no title, which has everything (review, 21 Dec).
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        MainActor.assumeIsolated {
            guard let header = watchedTable?.headerView else { return }
            let clicks: Set<NSEvent.EventType> = [.rightMouseDown, .rightMouseUp, .leftMouseDown,
                                                  .leftMouseUp, .otherMouseDown, .otherMouseUp]
            var index = -1
            if let event = NSApp.currentEvent, clicks.contains(event.type) {
                index = header.column(at: header.convert(event.locationInWindow, from: nil))
            }
            headerMenuBuilder?(index, menu)
        }
    }

    /// A click on a title sorts; a click on the edge between two (where a
    /// drag resizes) does not.
    @objc private func headerClicked(_ recognizer: NSClickGestureRecognizer) {
        MainActor.assumeIsolated {
            guard let header = recognizer.view as? NSTableHeaderView else { return }
            let point = recognizer.location(in: header)
            let index = header.column(at: point)
            guard index >= 0 else { return }
            let rect = header.headerRect(ofColumn: index)
            guard point.x - rect.minX > 4, rect.maxX - point.x > 4 else { return }
            headerClick?(index)
        }
    }

    @MainActor
    func setIndicator(_ new: Indicator?) {
        indicator = new
        if let table = watchedTable { applyIndicator(to: table) }
    }

    @MainActor
    private func applyIndicator(to table: NSTableView) {
        for (index, column) in table.tableColumns.enumerated() {
            let image: NSImage? = indicator?.column == index
                ? NSImage(named: indicator!.ascending ? "NSAscendingSortIndicator" : "NSDescendingSortIndicator")
                : nil
            if table.indicatorImage(in: column) !== image { table.setIndicatorImage(image, in: column) }
        }
    }

    /// How far above the first row the clip can start: its inset and, on
    /// macOS 27, the column titles that sit in its top (28 pt). Asked of the
    /// clip, so a system that lays the titles out above it is right too
    /// (review, 21 Dec).
    @MainActor
    private static func topInset(of table: NSTableView, in scroll: NSScrollView) -> CGFloat {
        let clip = scroll.contentView
        let farUp = NSRect(x: clip.bounds.minX, y: -1_000_000,
                           width: clip.bounds.width, height: clip.bounds.height)
        return max(0, -clip.constrainBoundsRect(farUp).origin.y)
    }

    /// The sidebar row already picked, clicked again: back to the top, as in
    /// Photka (Kika, 21 Dec).
    @MainActor
    func scrollToTop() {
        guard let table = tableView(), let scroll = table.enclosingScrollView else { return }
        let clip = scroll.contentView
        let top = NSPoint(x: clip.bounds.origin.x, y: -Self.topInset(of: table, in: scroll))
        guard abs(clip.bounds.origin.y - top.y) > 0.5 else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            clip.animator().setBoundsOrigin(top)
        } completionHandler: {
            scroll.reflectScrolledClipView(clip)
        }
    }

    /// false while the table is not on screen yet, or not yet as long as the list.
    @MainActor
    func reveal(row: Int) -> Bool {
        guard let table = tableView(), row >= 0, row < table.numberOfRows,
              let scroll = table.enclosingScrollView else { return false }
        // Centered, as the list did: the clip runs under the column titles
        // (its top inset), which a plain scrollRowToVisible leaves out.
        let clip = scroll.contentView
        let insets = scroll.contentInsets
        let topInset = Self.topInset(of: table, in: scroll)
        let visibleHeight = clip.bounds.height - topInset - insets.bottom
        let lowest = -topInset
        let highest = max(lowest, table.frame.height - clip.bounds.height + insets.bottom)
        let y = min(max(table.rect(ofRow: row).midY - visibleHeight / 2 - topInset, lowest), highest)
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: y))
        scroll.reflectScrolledClipView(clip)
        focus(table, tries: 20)
        return true
    }

    /// Gives the table the keyboard, so Up and Down go on from the row just
    /// shown. Search's sheet is often still closing when the row is shown:
    /// then once it has gone (review, 21 Dec).
    @MainActor
    private func focus(_ table: NSTableView, tries: Int) {
        guard let window = table.window else { return }
        guard window.attachedSheet != nil else {
            window.makeFirstResponder(table)
            return
        }
        guard tries > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self, weak table] in
            MainActor.assumeIsolated {
                guard let self, let table else { return }
                self.focus(table, tries: tries - 1)
            }
        }
    }

    /// Up or Down while nothing else takes them (no text field, no other
    /// list, no sheet): the table gets the keyboard and moves. The table
    /// answers arrows only once it has the keyboard, and at launch or after
    /// the list is rebuilt nothing has (the old list's rule; review, 21 Dec).
    @MainActor
    fileprivate func takeArrowKey(_ event: NSEvent) {
        // Only when nothing has the keyboard: a field, a list or a button
        // reached with Tab keeps its own arrows (review, 21 Dec). With Shift
        // too: ⇧↓ did nothing in a list opened after launch (31 Dec).
        guard event.keyCode == 125 || event.keyCode == 126,
              event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                .subtracting([.function, .numericPad, .shift]).isEmpty,
              let table = watchedTable, let window = table.window,
              event.window === window, window.attachedSheet == nil,
              window.firstResponder == nil || window.firstResponder === window
        else { return }
        window.makeFirstResponder(table)
    }

    /// A click on a row gives the table the keyboard, as in every Mac list:
    /// the row turns blue and the arrows go on from it. In a list opened after
    /// launch SwiftUI's rebuilt table picked the row and stayed gray (Kika's
    /// yes, 31 Dec). Not for the column titles, which lie over the rows.
    @MainActor
    fileprivate func takeClick(_ event: NSEvent) {
        guard let table = watchedTable, let window = table.window, event.window === window,
              window.attachedSheet == nil,
              table.visibleRect.contains(table.convert(event.locationInWindow, from: nil)),
              (window.firstResponder as? NSView)?.isDescendant(of: table) != true,
              window.contentView?.hitTest(event.locationInWindow)?.isDescendant(of: table) == true
        else { return }
        window.makeFirstResponder(table)
    }

    /// Columns wider than the list (seen at launch with a column hidden: the
    /// table is first laid out wider, then not shrunk back) are fitted again.
    /// The table being watched, and its column notices.
    private weak var watchedTable: NSTableView?
    /// The anchor that found it: while that anchor counts, the table is used
    /// again without searching the window (a resize asks every frame).
    private weak var watchedAnchor: NSView?
    private var observers: [NSObjectProtocol] = []
    private var fitPending = false

    @MainActor
    func fitColumns() {
        guard let table = tableView(), let scroll = table.enclosingScrollView else { return }
        watch(table)
        fixRowHeight(table)
        // Never while she drags a column edge: that width is hers.
        guard (table.headerView?.resizedColumn ?? -1) < 0 else { return }
        let used = table.tableColumns.reduce(0) { $0 + $1.width }
            + CGFloat(table.tableColumns.count) * table.intercellSpacing.width
        // What she sees: on macOS 26+ the scroll view runs under the sidebar
        // and starts its content after an inset. At launch the table can
        // fill its columns to the whole width before the inset comes, and
        // the end of the row then sits under the inspector.
        let visible = scroll.contentView.bounds.width - scroll.contentInsets.left - scroll.contentInsets.right
        guard visible > 0, used > visible + 1 else { return }
        if table.frame.width > visible + 1 {
            table.setFrameSize(NSSize(width: visible, height: table.frame.height))
        }
        table.sizeToFit()
    }

    /// Every row is one line, so one height: the table measured each row's
    /// SwiftUI layout as it scrolled in (most of what a scroll cost after the
    /// row copies, 21 Dec). The height stays the one SwiftUI sets.
    @MainActor
    private func fixRowHeight(_ table: NSTableView) {
        if table.usesAutomaticRowHeights { table.usesAutomaticRowHeights = false }
    }

    /// The table widens its columns when it has room (at launch the list is
    /// wide until the inspector slides in) and does not narrow them again
    /// when the room goes, so a column change and a change of the list's
    /// size are both checked, in one pass per burst.
    @MainActor
    private func watch(_ table: NSTableView) {
        watchedAnchor = anchor
        guard table !== watchedTable else { return }
        fixRowHeight(table)
        if let header = table.headerView {
            header.menu = headerMenu
            headerClickRecognizer.view?.removeGestureRecognizer(headerClickRecognizer)
            header.addGestureRecognizer(headerClickRecognizer)
        }
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        watchedTable = table
        let center = NotificationCenter.default
        let refit: (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.fitPending else { return }
                self.fitPending = true
                DispatchQueue.main.async {
                    self.fitPending = false
                    self.fitColumns()
                }
            }
        }
        observers.append(center.addObserver(forName: NSTableView.columnDidResizeNotification,
                                            object: table, queue: .main, using: refit))
        if let scroll = table.enclosingScrollView {
            scroll.postsFrameChangedNotifications = true
            observers.append(center.addObserver(forName: NSView.frameDidChangeNotification,
                                                object: scroll, queue: .main, using: refit))
        }
        applyIndicator(to: table)
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    /// The table whose scroll view holds the anchor's center (the sidebar's
    /// list is in another column).
    @MainActor
    private func tableView() -> NSTableView? {
        guard let anchor, let root = anchor.window?.contentView else { return nil }
        if let table = watchedTable, table.window != nil, anchor === watchedAnchor { return table }
        let frame = anchor.convert(anchor.bounds, to: nil)
        let center = NSPoint(x: frame.midX, y: frame.midY)
        var stack: [NSView] = [root]
        while let view = stack.popLast() {
            if let table = view as? NSTableView {
                if let scroll = table.enclosingScrollView,
                   scroll.convert(scroll.bounds, to: nil).contains(center) {
                    return table
                }
                // Another table (the sidebar's): its rows are not searched.
                continue
            }
            stack.append(contentsOf: view.subviews)
        }
        return nil
    }

    /// The anchor left the window for good (the window closed): nothing here
    /// keeps the list's view, so the handle and its notices go with it (the
    /// title closures held the view, which holds the handle).
    @MainActor
    fileprivate func detach() {
        headerMenuBuilder = nil
        headerClick = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        headerClickRecognizer.view?.removeGestureRecognizer(headerClickRecognizer)
        watchedTable = nil
        watchedAnchor = nil
        anchor = nil
    }
}

/// The repo table's shaded rows in light (Kika, 21 Dec: she could not see
/// them). AppKit takes a table's two row colors from NSColor's class
/// property, for every table (macOS 27 asks the old name,
/// `controlAlternatingRowBackgroundColors`; the new one is changed too in
/// case a later system asks it). Only the repo table shades its rows, so the
/// app's answer is changed once, at launch: white and `ShelfTheme.stripeNS`
/// in light, the system's own pair in dark.
enum TableStripes {
    private static var installed = false

    @MainActor
    static func install() {
        guard !installed else { return }
        installed = true
        for name in ["alternatingContentBackgroundColors", "controlAlternatingRowBackgroundColors"] {
            let selector = NSSelectorFromString(name)
            guard let method = class_getClassMethod(NSColor.self, selector) else { continue }
            typealias Getter = @convention(c) (AnyClass, Selector) -> NSArray
            let original = unsafeBitCast(method_getImplementation(method), to: Getter.self)
            let system = original(NSColor.self, selector) as? [NSColor] ?? []
            guard system.count >= 2 else { continue }
            let pair: NSArray = [ShelfTheme.tableNSOver(system[0]), ShelfTheme.stripeNS(dark: system[1])]
            let replacement: @convention(block) (AnyObject) -> NSArray = { _ in pair }
            method_setImplementation(method, imp_implementationWithBlock(replacement))
        }
    }
}

/// The anchor counts only while it is in the window: when the table is
/// rebuilt (a new list) SwiftUI updates the old one after making the new one,
/// so the last view to join the window is the one to use.
private struct ListTableAnchor: NSViewRepresentable {
    let handle: ListTableHandle
    let headerMenu: (Int, NSMenu) -> Void
    let headerClick: (Int) -> Void
    let sortIndicator: ListTableHandle.Indicator?

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView()
        update(view)
        return view
    }

    func updateNSView(_ view: AnchorView, context: Context) {
        update(view)
    }

    private func update(_ view: AnchorView) {
        view.handle = handle
        view.headerMenu = headerMenu
        view.headerClick = headerClick
        handle.headerMenuBuilder = headerMenu
        handle.headerClick = headerClick
        handle.setIndicator(sortIndicator)
    }

    final class AnchorView: NSView {
        weak var handle: ListTableHandle?
        /// Given to the handle again when this anchor joins the window: an
        /// old anchor leaving first takes them away.
        var headerMenu: ((Int, NSMenu) -> Void)?
        var headerClick: ((Int) -> Void)?
        private var inputMonitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        deinit {
            if let inputMonitor { NSEvent.removeMonitor(inputMonitor) }
        }

        /// It has the table's frame: a new size may leave the columns too wide.
        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil, self.handle?.anchor === self else { return }
                self.handle?.fitColumns()
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let inputMonitor { NSEvent.removeMonitor(inputMonitor) }
            inputMonitor = nil
            if window != nil {
                handle?.anchor = self
                handle?.headerMenuBuilder = headerMenu
                handle?.headerClick = headerClick
                // Looks at the key or the click and passes it on: the table,
                // once it has the keyboard, moves.
                inputMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { [weak self] event in
                    if let self, self.handle?.anchor === self {
                        if event.type == .keyDown { self.handle?.takeArrowKey(event) } else { self.handle?.takeClick(event) }
                    }
                    return event
                }
                // The table settles its columns over the first moments (the
                // inspector slides in at launch): look again a few times.
                for delay in [0.15, 0.5, 1.0, 2.0] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                        guard let self, self.window != nil, self.handle?.anchor === self else { return }
                        self.handle?.fitColumns()
                    }
                }
            } else if handle?.anchor === self {
                handle?.detach()
            }
        }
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
