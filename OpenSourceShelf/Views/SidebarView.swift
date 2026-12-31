import AppKit
import SwiftUI
import SwiftData

private struct SidebarFilterCounts {
    private var counts: [SidebarItem: Int] = [:]

    init(projects: [ToolProject]) {
        counts = SidebarItem.catalogCounts(projects)
    }

    func count(for item: SidebarItem) -> Int {
        counts[item, default: 0]
    }
}

/// Every number the sidebar shows, from one pass over the shelf: the list
/// counts, each folder's size and whether it holds a clone (its Pull Repos),
/// and the repos by link for the fits counts.
private struct SidebarTotals {
    let counts: SidebarFilterCounts
    let folderCounts: [UUID: Int]
    let foldersWithClones: Set<UUID>
    let fitsByKey: [String: ToolProject]

    init(projects: [ToolProject], withFits: Bool) {
        counts = SidebarFilterCounts(projects: projects)
        var sizes: [UUID: Int] = [:]
        var cloned = Set<UUID>()
        for project in projects {
            guard let folderID = project.folderID else { continue }
            sizes[folderID, default: 0] += 1
            if !cloned.contains(folderID), CatalogCloneService.isCloned(project) {
                cloned.insert(folderID)
            }
        }
        folderCounts = sizes
        foldersWithClones = cloned
        fitsByKey = withFits ? FitsListModel.byKey(projects) : [:]
    }
}

/// What the My Repos counts come from: the shelf, the saved fits, the Fits
/// filter and the GitHub facts (review 21 Dec: worked out on every click).
private struct SidebarFitCountsKey: Equatable {
    let stamp: CatalogStamp
    let fits: Int
    let repos: Int
    let filter: FitSettings
    let facts: Int
}

private struct SidebarTotalsKey: Equatable {
    let stamp: CatalogStamp
    let withFits: Bool
}

private typealias SidebarTagRows = [(key: String, name: String, count: Int)]

private struct SidebarTagsKey: Equatable {
    let stamp: CatalogStamp
    let mode: SidebarTagRanking.Mode
}

private struct SidebarPickedTagKey: Equatable {
    let stamp: CatalogStamp
    let key: String
}

/// Shields the sidebar from ContentView re-renders it doesn't care about (every
/// list click re-renders ContentView). Without it SwiftUI re-ran SidebarView's
/// body on each click — a full recount of every category and tag over the whole
/// catalog. `current` is the selection *value*: comparing through the binding
/// would read the same live storage on both sides and always match. Catalog
/// changes still reach SidebarView through its own @Query.
struct SidebarColumnHost: View, Equatable {
    let current: ShelfSelection?
    @Binding var selection: ShelfSelection?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.current == rhs.current
    }

    var body: some View {
        SidebarView(selection: $selection)
    }
}

struct SidebarView: View {
    @Binding var selection: ShelfSelection?
    @Environment(\.modelContext) private var modelContext
    /// The Cloned count reads the disk, not SwiftData; a clone added or removed
    /// bumps this store, which re-renders the sidebar.
    @EnvironmentObject private var appRefreshStore: AppRefreshStore
    @Query(sort: \ToolProject.name) private var allProjects: [ToolProject]
    @Query(sort: \CatalogFolder.sortIndex) private var folders: [CatalogFolder]
    @Query(sort: \MyRepo.sortIndex) private var myRepos: [MyRepo]
    @Query private var repoFits: [RepoFit]
    @ObservedObject private var fitsRunner = ProjectFitsRunner.shared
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

    /// Settings > Layout: section order and hidden ones.
    @AppStorage(SidebarLayout.storageKey) private var sidebarLayoutJSON = ""
    private var sidebarLayout: SidebarLayout {
        sidebarLayoutJSON.isEmpty ? SidebarLayout() : SidebarLayout.current()
    }
    @State private var renameTarget: CatalogFolder?
    /// Right-click a repo under My Repos > Filter: its popover.
    @State private var filterPopoverFor: UUID?
    @Environment(\.openSettings) private var openSettings
    @AppStorage(SettingsView.tabKey) private var settingsTab = "general"
    @State private var deleteTarget: CatalogFolder?
    @State private var draftName = ""
    /// Collapsed/expanded per section, remembered across launches.
    @AppStorage("reshelf.sidebar.foldersExpanded") private var foldersExpanded = true
    /// What shows under Library: All (today's sidebar) or one part.
    @AppStorage(SidebarPart.storageKey) private var shownPart = SidebarPart.all
    @AppStorage("reshelf.sidebar.myReposExpanded") private var myReposExpanded = true
    @AppStorage("reshelf.sidebar.categoriesExpanded") private var categoriesExpanded = true
    @AppStorage("reshelf.sidebar.tagsExpanded") private var tagsExpanded = true
    /// Set in Settings → General → Sidebar Tags.
    @AppStorage(SidebarTagRanking.modeKey) private var tagsMode: SidebarTagRanking.Mode = .top
    @AppStorage("reshelf.sidebar.showAllTags") private var showAllTags = false
    @AppStorage("reshelf.sidebar.showAllMyRepos") private var showAllMyRepos = false
    /// My Repos listed before "Show more", so a long list does not push the
    /// categories out of sight (Kika, round 2).
    static let myReposShownFolded = 5
    /// Tags listed before "Show more": the long list read as clutter.
    static let tagsShownFolded = 8

    /// The numbers and tag rows as last worked out. Picking a row changes none
    /// of them, so it only reads them (speed fix, 20 Dec: each click recounted
    /// 9,948 tags and every folder). A shelf move is a save, which `stamp`
    /// sees, so the counts still follow it.
    @State private var totalsMemo = CatalogMemo<SidebarTotalsKey, SidebarTotals>()
    @State private var tagsMemo = CatalogMemo<SidebarTagsKey, SidebarTagRows>()
    @State private var pickedTagMemo = CatalogMemo<SidebarPickedTagKey, SidebarTagRows.Element?>()
    @State private var fitCountsMemo = CatalogMemo<SidebarFitCountsKey, [UUID: Int]>()

    private var stamp: CatalogStamp {
        CatalogStamp(saves: CatalogSave.revision, rows: allProjects.count,
                     refresh: appRefreshStore.catalogRevision)
    }

    var body: some View {
        // Worked out once per change of the shelf, not once per click.
        let stamp = self.stamp
        let projects = allProjects
        let withFits = !myRepos.isEmpty
        // The fits counts need the repos by link only when she has repos.
        let totals = totalsMemo.value(for: SidebarTotalsKey(stamp: stamp, withFits: withFits)) { SidebarTotals(projects: projects, withFits: withFits) }
        let counts = totals.counts
        let categories = SidebarItem.sidebarCategoryItems.filter {
            counts.count(for: $0) > 0 || selection == .builtin($0)
        }
        var tags = tagsMemo.value(for: SidebarTagsKey(stamp: stamp, mode: tagsMode)) {
            SidebarTagRanking.tags(in: projects, mode: tagsMode)
        }
        // A tag picked from the inspector may sit outside the top list; keep its
        // row visible so the selection has somewhere to show.
        if let key = selection?.tagName, !tags.contains(where: { $0.key == key }),
           let picked = pickedTagMemo.value(for: SidebarPickedTagKey(stamp: stamp, key: key), compute: {
               SidebarTagRanking.tag(forKey: key, in: projects)
           }) {
            tags.append(picked)
        }
        let fitsByKey = totals.fitsByKey
        let fitCounts = fitCountsMemo.value(for: SidebarFitCountsKey(
            stamp: stamp, fits: repoFits.count, repos: myRepos.count,
            filter: mainFitSettings, facts: ProjectFitsRunner.metadataRevision)) {
            Dictionary(myRepos.map { ($0.id, visibleFitCount(of: $0, byKey: fitsByKey)) }, uniquingKeysWith: { first, _ in first })
        }
        // The foot menu offers only parts that are shown in Settings > Layout
        // and have rows (review C9): picking an empty one showed Library alone.
        let menuParts = sidebarLayout.visibleOrder.filter { name in
            switch name {
            case "My Repos": return true  // its + adds the first one
            case "Folders": return !folders.isEmpty
            case "Categories": return !categories.isEmpty
            case "Tags": return !tags.isEmpty
            default: return false
            }
        }
        return VStack(spacing: 0) {
            // Only the window's buttons sit in this row; the owl lives in the
            // foot (Kika, 29 Nov: "just the icon no text, cleaner").
            // Its line drawn as the inspector's top line: open, 20 pt from
            // both edges, on the same height (30 Nov).
            AlignedSplitColumnHeader(sideInset: 20) { Color.clear }

            List(selection: $selection) {
                ForEach(SidebarPart.sections(sidebarLayout.visibleOrder, showing: menuParts.contains(shownPart) ? shownPart : SidebarPart.all), id: \.self) { name in
                    sidebarSection(name, counts: counts, totals: totals, categories: categories, tags: tags, fitCounts: fitCounts)
                }
            }
            .listStyle(.sidebar)
            .background(SidebarReclickMonitor())
            .environment(\.sidebarSelected, selection)
            .listSectionSeparator(.hidden, edges: .top)
            .quietScrollBars()
            // Scrolled rows stop under the top row: without this they drew on
            // behind the traffic lights, the owl and the name (Kika, 29 Nov:
            // "overlapping on scroll"). The system's blur over them is hidden
            // on purpose (hideTitlebarBackdrops), so nothing covered them.
            .clipped()
            .sidebarListBackground()
            // Top breathing room tuned so the first sidebar row aligns with the
            // first row of the main list (measured 3pt higher otherwise) while the
            // header divider stays aligned with the list/inspector dividers.
            // "Library" on the line of the inspector's first heading
            // (METADATA): its baseline sat 17 pt higher in the VM, 16 on her
            // screen (29 Nov).
            .contentMargins(.top, 11, for: .scrollContent)
            // (The sidebar List ignores a larger content margin; padding moves it.)
            .safeAreaPadding(.top, ShelfLayout.sidebarHeadingDrop)
            // The last row clears the foot at the end of the scroll.
            .contentMargins(.bottom, 8, for: .scrollContent)

            .alert("Rename Folder", isPresented: presenting($renameTarget)) {
                TextField("Name", text: $draftName)
                Button("Rename") {
                    // A blank name keeps the old one: nothing to warn about.
                    let blank = draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    if !blank, let folder = renameTarget,
                       !CatalogFolderService.rename(folder, to: draftName, in: modelContext) {
                        let alert = NSAlert()
                        alert.alertStyle = .warning
                        alert.messageText = "That folder name is already used"
                        alert.informativeText = "Another folder already has this name, ignoring capitals. Nothing was renamed."
                        alert.addButton(withTitle: "OK")
                        alert.runModal()
                    }
                    renameTarget = nil
                }
                .disabled(draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Cancel", role: .cancel) { renameTarget = nil }
            }
            .onChange(of: renameTarget) { _, folder in
                draftName = folder?.name ?? ""
            }
            .onChange(of: selection) { _, new in
                // Something picked a row in a part the menu hides (a tag from
                // the inspector, a repo just added under My Repos, a folder or a
                // category from a menu): the sidebar shows that part.
                let adopted = SidebarPart.adopting(SidebarPart.part(of: new), shown: shownPart,
                                                   visible: sidebarLayout.visibleOrder)
                if adopted != shownPart { shownPart = adopted }
                if new?.tagName != nil { tagsExpanded = true }
                // A repo just added (or picked from the Shelf menu) must be
                // visible even when the section was folded.
                if new?.myRepoID != nil { myReposExpanded = true }
            }
            .alert("Delete Folder?", isPresented: presenting($deleteTarget)) {
                Button("Delete Folder", role: .destructive) {
                    if let folder = deleteTarget {
                        let folderID = folder.id
                        var backupFails = false
                        if CatalogFolderService.delete(folder, in: modelContext,
                                                       backupFailed: { backupFails = true }) != nil {
                            // Only once it is gone: a failed delete keeps the
                            // folder, and the list stays on it (review A14).
                            if selection == .folder(folderID) {
                                selection = .builtin(.allProjects)
                            }
                        } else if backupFails {
                            let alert = NSAlert()
                            alert.alertStyle = .warning
                            alert.messageText = "Couldn't save a backup"
                            alert.informativeText = "The folder was not deleted. Check that the disk has free space, then try again."
                            alert.addButton(withTitle: "OK")
                            alert.runModal()
                        }
                    }
                    deleteTarget = nil
                }
                Button("Cancel", role: .cancel) { deleteTarget = nil }
            } message: {
                if let folder = deleteTarget {
                    let count = CatalogFolderService.projectCount(for: folder, in: modelContext)
                    Text("\(count) repo\(count == 1 ? "" : "s") will no longer be grouped. Nothing is deleted — they keep their shelf, their clone and their notes.")
                }
            }

            // Kika's pick B (29 Nov): the foot picks what shows under Library.
            // Outside the list, so rows never scroll under it; on the list's
            // and the inspector's foot line.
            SidebarPartMenu(shown: $shownPart, parts: menuParts)
                .onChange(of: shownPart) { _, part in
                    // The list never stays on a row the sidebar no longer
                    // shows (review W4): back to All Repos.
                    if part != SidebarPart.all, let owner = SidebarPart.part(of: selection), owner != part {
                        selection = .builtin(.allProjects)
                    }
                }
                .onChange(of: menuParts) { _, parts in
                    // A remembered part hidden in Settings or emptied reads
                    // All, and says so (review W5).
                    if shownPart != SidebarPart.all, !parts.contains(shownPart) { shownPart = SidebarPart.all }
                }
                .onAppear {
                    if shownPart != SidebarPart.all, !menuParts.contains(shownPart) { shownPart = SidebarPart.all }
                }
        }
        // The sidebar's own flat shade and the line between the columns.
        .sidebarColumnChrome()
        // The header row IS the title bar: lay the column out from the window's
        // top edge instead of below the system title-bar inset. All three columns
        // do this, so their header dividers align by construction — no measured
        // nudge constants (which broke whenever macOS changed its insets).
        .ignoresSafeArea(.container, edges: .top)
        .hidesTopScrollEdgeEffect()
    }

    /// Section heading that toggles its section on click — the native hover
    /// chevron alone is easy to miss.
    private func collapsibleHeader(_ section: SidebarSection, isExpanded: Binding<Bool>) -> some View {
        Text(section.rawValue)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.2)) { isExpanded.wrappedValue.toggle() }
            }
            .help(isExpanded.wrappedValue ? "Hide \(section.rawValue)" : "Show \(section.rawValue)")
    }

    /// One sidebar section by its name; the order and the hidden ones come
    /// from Settings > Layout (`SidebarLayout`).
    @ViewBuilder
    private func sidebarSection(_ name: String, counts: SidebarFilterCounts, totals: SidebarTotals,
                                categories: [SidebarItem], tags: [(key: String, name: String, count: Int)],
                                fitCounts: [UUID: Int]) -> some View {
        switch name {
        case "Library":
        Section(SidebarSection.library.rawValue) {
            SidebarRow(item: .allProjects, count: counts.count(for: .allProjects))
            SidebarRow(item: .topShelf, count: counts.count(for: .topShelf))
            SidebarRow(item: .collector, count: counts.count(for: .collector))
            SidebarRow(item: .yardSale, count: counts.count(for: .yardSale))
            SidebarRow(item: .cloned, count: counts.count(for: .cloned))
            SidebarRow(item: .reshelfed, count: counts.count(for: .reshelfed))
        }
        case "My Repos":
        // Her own repos (Project fits). Always shown: the + in its
        // heading is where she adds the first one.
        Section(isExpanded: $myReposExpanded) {
            if let batch = fitsRunner.batch {
                FitsBatchRow(batch: batch) { fitsRunner.stopAll() }
            }
            ForEach(visibleMyRepos) { repo in
                MyRepoSidebarRow(
                    repo: repo,
                    count: fitCounts[repo.id] ?? 0,
                    isRunning: fitsRunner.isRunning(repo.id)
                )
                .contextMenu { myRepoMenu(repo) }
                .popover(isPresented: Binding(
                    get: { filterPopoverFor == repo.id },
                    set: { if !$0 { filterPopoverFor = nil } }), arrowEdge: .trailing) {
                    RepoFitFilterPopover(repoID: repo.id)
                }
            }
            if myRepos.count > Self.myReposShownFolded {
                ShowMoreTagsRow(hidden: myRepos.count - Self.myReposShownFolded, showsAll: $showAllMyRepos)
            }
        } header: {
            HStack {
                collapsibleHeader(.myRepos, isExpanded: $myReposExpanded)
                    .contextMenu { myReposHeadingMenu }
                Spacer()
                Button {
                    NotificationCenter.default.post(name: .addMyRepos, object: nil)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // Section headings end 12 pt further right than the rows'
                // counts (measured at 2x); the + sits on the counts' edge.
                .padding(.trailing, 12)
                .help("Add Your Repos to the Sidebar")
                .accessibilityLabel("Add Your Repos to the Sidebar")
            }
        }
        case "Folders":
        // Only when folders exist — an empty heading would be noise on a
        // fresh install, and folders are opt-in by nature.
        if !folders.isEmpty {
            // Collapsible: hover the heading for the native chevron, or
            // click the heading itself.
            Section(isExpanded: $foldersExpanded) {
                ForEach(folders) { folder in
                    FolderSidebarRow(
                        folder: folder,
                        count: totals.folderCounts[folder.id] ?? 0
                    )
                    .contextMenu {
                        Button("Pull Repos") {
                            NotificationCenter.default.post(name: .pullFolderClones, object: folder.id)
                        }
                        .disabled(!totals.foldersWithClones.contains(folder.id))
                        Divider()
                        Button("Rename") { renameTarget = folder }
                        Button("Delete Folder") { deleteTarget = folder }
                    }
                }
            } header: {
                collapsibleHeader(.folders, isExpanded: $foldersExpanded)
            }
        }
        case "Categories":
        if !categories.isEmpty {
            Section(isExpanded: $categoriesExpanded) {
                ForEach(categories) { item in
                    SidebarRow(item: item, count: counts.count(for: item))
                }
            } header: {
                collapsibleHeader(.categories, isExpanded: $categoriesExpanded)
            }
        }
        case "Tags":
        if !tags.isEmpty {
            Section(isExpanded: $tagsExpanded) {
                ForEach(visibleTags(tags), id: \.key) { tag in
                    TagSidebarRow(key: tag.key, name: tag.name, count: tag.count)
                }
                if tags.count > Self.tagsShownFolded {
                    ShowMoreTagsRow(hidden: tags.count - Self.tagsShownFolded, showsAll: $showAllTags)
                }
            } header: {
                collapsibleHeader(.tags, isExpanded: $tagsExpanded)
            }
        }
        default:
            EmptyView()
        }
    }

    /// The folded list keeps the picked repo visible even past the cut.
    private var visibleMyRepos: [MyRepo] {
        let picked = selection?.myRepoID
        return SidebarFold.visible(myRepos, limit: Self.myReposShownFolded, showAll: showAllMyRepos) { $0.id == picked }
    }

    /// The folded tag list keeps a selected tag visible even past the cut.
    private func visibleTags(_ tags: [(key: String, name: String, count: Int)]) -> [(key: String, name: String, count: Int)] {
        guard !showAllTags, tags.count > Self.tagsShownFolded else { return tags }
        var shown = Array(tags.prefix(Self.tagsShownFolded))
        if let key = selection?.tagName, !shown.contains(where: { $0.key == key }),
           let picked = tags.first(where: { $0.key == key }) {
            shown.append(picked)
        }
        return shown
    }

    /// Same count as the list shows (hidden and filtered fits left out).
    private func visibleFitCount(of repo: MyRepo, byKey: [String: ToolProject]) -> Int {
        let settings = FitSettings.resolved(ownJSON: repo.fitSettingsJSON, main: mainFitSettings)
        return FitsListModel.shown(repoFits, byKey: byKey, repo: repo, filters: settings.filters,
                                   limit: settings.limit, facts: ProjectFitsRunner.facts()).count
    }

    /// Right-click on one of her repos. Plain words, no "…" (Kika's rule for
    /// right-click menus).
    @ViewBuilder
    private func myRepoMenu(_ repo: MyRepo) -> some View {
        if fitsRunner.isRunning(repo.id) {
            Button("Stop Finding Fits") { fitsRunner.stop(repo.id) }
        } else {
            Button(repo.lastRunAt == nil ? "Find Fits" : "New Fits") {
                NotificationCenter.default.post(name: .findFitsAgain, object: repo.id)
            }
            .help("Looks only at shelf repos new or changed since the last run")
            if repo.lastRunAt != nil {
                Button("Analyze All Fits") {
                    NotificationCenter.default.post(name: .checkAllFitsAgain, object: repo.id)
                }
                .help("Looks at your whole shelf again")
            }
        }
        Button("Filter") { filterPopoverFor = repo.id }
            .help("This repo's own Fits filter")
        Button("Show Hidden Fits") {
            NotificationCenter.default.post(name: .showHiddenFits, object: repo.id)
        }
        .disabled(!repoFits.contains { $0.myRepoID == repo.id && $0.isHidden })
        if let url = WebLink.url(repo.githubURL) {
            Button("Open on GitHub") { NSWorkspace.shared.open(url) }
        }
        Divider()
        Button("Remove from Sidebar") {
            fitsRunner.stop(repo.id)
            let id = repo.id
            // The fits list and hidden ones go with it; a backup keeps them,
            // and without one nothing is removed.
            guard ProjectFitsService.removeWithBackup(repo, in: modelContext) else {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = "Couldn't save a backup"
                alert.informativeText = "The repo was not removed. Check that the disk has free space, then try again."
                alert.addButton(withTitle: "OK")
                alert.runModal()
                return
            }
            if selection == .myRepo(id) { selection = .builtin(.allProjects) }
        }
    }

    /// Right-click the My Repos heading: the same words, for all her repos.
    @ViewBuilder
    private var myReposHeadingMenu: some View {
        if fitsRunner.batch != nil {
            Button("Stop Finding Fits") { fitsRunner.stopAll() }
        } else {
            Button("New Fits") {
                NotificationCenter.default.post(name: .fitsForAllRepos, object: "new")
            }
            .disabled(myRepos.isEmpty)
            Button("Analyze All Fits") {
                NotificationCenter.default.post(name: .fitsForAllRepos, object: "all")
            }
            .disabled(myRepos.isEmpty)
        }
        Divider()
        Button("Filter") {
            settingsTab = "fits"
            openSettings()
        }
    }

    /// `.alert(isPresented:)` wants a Bool; the state that matters is which
    /// folder. Dismissing clears the target.
    private func presenting<T>(_ target: Binding<T?>) -> Binding<Bool> {
        Binding(
            get: { target.wrappedValue != nil },
            set: { if !$0 { target.wrappedValue = nil } }
        )
    }
}

/// A tag row: filters the list to repos carrying that GitHub topic.
private struct TagSidebarRow: View {
    let key: String
    let name: String
    let count: Int

    var body: some View {
        HStack {
            // "#", not a tag shape: a column of tag shapes read busy (Kika's
            // pick B, 21 Dec); it matches the list title "#swift".
            Image(systemName: "number")
                .font(.system(size: ShelfLayout.rowIconSize, weight: .light))
                .frame(width: 20)
                .foregroundStyle(.secondary)
            Text(name)
                .font(.system(size: ShelfLayout.rowTextSize))
                .lineLimit(1)
            Spacer()
            SidebarCount(count)
        }
        .padding(.vertical, 2)
        .tag(ShelfSelection.tag(key))
        .sidebarRowLook(ShelfSelection.tag(key))
    }
}

/// Which GitHub topics the sidebar's Tags section offers. Tags cut across
/// categories — "swift" finds every Swift repo whatever its category — so
/// only pure noise ("open-source", "awesome") is skipped.
enum SidebarTagRanking {
    static let modeKey = "reshelf.sidebar.tagsMode"

    enum Mode: String {
        case top, recent
    }

    static let limit = 15
    /// How many of the newest repos "Recent" looks at.
    static let recentWindow = 40

    /// "menu-bar" and "menubar" are the same tag: grouped under one key.
    /// "+" and "#" stay, so C, C++ and C# are three tags.
    static func key(for tag: String) -> String {
        SidebarTagKey.key(for: tag)
    }

    static func tags(in projects: [ToolProject], mode: Mode) -> [(key: String, name: String, count: Int)] {
        // Counts always cover the whole shelf, so a row's number matches what
        // clicking it shows. Mode only changes *which* tags are listed.
        var totals: [String: Int] = [:]
        var spellings: [String: [String: Int]] = [:]
        for project in projects {
            var seen = Set<String>()
            for raw in project.tags {
                let tag = raw.lowercased()
                guard isUseful(tag) else { continue }
                let k = key(for: tag)
                spellings[k, default: [:]][tag, default: 0] += 1
                if seen.insert(k).inserted { totals[k, default: 0] += 1 }
            }
        }
        let names: [String]
        switch mode {
        case .top:
            names = totals.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
        case .recent:
            // Rank by how often a tag shows up among the newest repos; the
            // shelf-wide total breaks ties.
            var recent: [String: Int] = [:]
            for project in NewestRepos.prefix(projects, recentWindow) {
                for tag in Set(project.tags.map { key(for: $0) }) where totals[tag] != nil {
                    recent[tag, default: 0] += 1
                }
            }
            names = recent.keys.sorted {
                (recent[$0]!, totals[$0]!, $1) > (recent[$1]!, totals[$1]!, $0)
            }
        }
        // Show the spelling used most ("menu-bar" over "menubar").
        return names.prefix(limit).map { k in
            let name = spellings[k]?.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? k
            return (k, name, totals[k] ?? 0)
        }
    }

    /// One tag's row data by key, whether or not it made the ranked list.
    static func tag(forKey key: String, in projects: [ToolProject]) -> (key: String, name: String, count: Int)? {
        var spellings: [String: Int] = [:]
        var count = 0
        for project in projects {
            let matches = project.tags.filter { self.key(for: $0) == key }
            guard !matches.isEmpty else { continue }
            count += 1
            for tag in matches { spellings[tag.lowercased(), default: 0] += 1 }
        }
        guard count > 0 else { return nil }
        let name = spellings.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? key
        return (key, name, count)
    }

    private static let redundant: Set<String> = {
        Set(["open-source", "hacktoberfest", "awesome", "awesome-list"].map(key(for:)))
    }()

    static func isUseful(_ tag: String) -> Bool {
        !tag.isEmpty && !redundant.contains(key(for: tag))
    }
}

/// One of her own repos: shows its saved fits in the list. A spinner while
/// Find Fits runs, the number of fits otherwise.
private struct MyRepoSidebarRow: View {
    let repo: MyRepo
    let count: Int
    let isRunning: Bool

    var body: some View {
        HStack {
            GitHubMarkIcon(size: 13)
                .frame(width: 20)
                .foregroundStyle(.secondary)
            Text(repo.displayName)
                .font(.system(size: ShelfLayout.rowTextSize))
                .lineLimit(1)
            Spacer()
            if repo.hasOwnFitSettings {
                // Quiet mark: this repo has its own Fits filter.
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(ShelfTheme.muted)
                    .help("Its own Fits filter")
            }
            if isRunning {
                ProgressView()
                    .controlSize(.mini)
            } else if count > 0 {
                SidebarCount(count)
            }
        }
        .padding(.vertical, 2)
        .help(repo.fullName)
        .tag(ShelfSelection.myRepo(repo.id))
        .sidebarRowLook(ShelfSelection.myRepo(repo.id))
    }
}

/// A folder row: a filter like any other, distinguished by the folder icon.
/// Deliberately not expandable — selecting it already shows exactly its members,
/// so a tree would list the same names twice.
private struct FolderSidebarRow: View {
    let folder: CatalogFolder
    let count: Int

    var body: some View {
        HStack {
            Image(systemName: "folder")
                .font(.system(size: ShelfLayout.rowIconSize, weight: .light))
                .frame(width: 20)
                .foregroundStyle(.secondary)
            Text(folder.name)
                .font(.system(size: ShelfLayout.rowTextSize))
            Spacer()
            if count > 0 {
                SidebarCount(count)
            }
        }
        .padding(.vertical, 2)
        .tag(ShelfSelection.folder(folder.id))
        .sidebarRowLook(ShelfSelection.folder(folder.id))
    }
}

struct SidebarRow: View {
    let item: SidebarItem
    var count: Int?

    var body: some View {
        HStack {
            if item == .reshelfed {
                ReshelfOwlMark(size: ShelfLayout.rowIconSize)
                    .foregroundStyle(Color.secondary)
                    .frame(width: 20)
            } else if item == .allProjects {
                GitLogomarkIcon(size: ShelfLayout.rowIconSize)
                    .foregroundStyle(Color.secondary)
                    .frame(width: 20)
            } else if item == .collector {
                FindsJarIcon(size: ShelfLayout.rowIconSize)
                    .foregroundStyle(Color.secondary)
                    .frame(width: 20)
            } else {
                Image(systemName: item.icon)
                    .font(.system(size: ShelfLayout.rowIconSize, weight: .light))
                    .frame(width: 20)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(item.sidebarTint ?? Color.secondary)
            }
            Text(item.title)
                .font(.system(size: ShelfLayout.rowTextSize))
            Spacer()
            if let count, count > 0 {
                SidebarCount(count)
            }
        }
        .padding(.vertical, 2)
        .tag(ShelfSelection.builtin(item))
        .sidebarRowLook(ShelfSelection.builtin(item))
    }
}

/// A row count: plain light digits, no box (the boxed count read as dated).
private struct SidebarCount: View {
    let count: Int
    init(_ count: Int) { self.count = count }

    var body: some View {
        Text("\(count)")
            .font(.system(size: 11))
            .monospacedDigit()
            .foregroundStyle(ShelfTheme.muted)
    }
}

/// "Show 7 more" / "Show less" under the folded tag list (and My Repos).
private struct ShowMoreTagsRow: View {
    let hidden: Int
    @Binding var showsAll: Bool

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { showsAll.toggle() }
        } label: {
            Text(showsAll ? "Show less" : "Show \(hidden) more")
                .font(.system(size: 12))
                // A link, not a dimmed row (look review 3).
                .foregroundStyle(ShelfTheme.link)
                .padding(.leading, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .selectionDisabled()
    }
}

extension SidebarItem {
    /// One quiet tint for the shelves people steer by; the rest stay grey.
    /// The list rows reuse it for their shelf icons.
    var sidebarTint: Color? {
        // Cloned has no tint since 20 Dec: its shape says it, and the
        // window keeps to the blue, the sage and the coral (Kika's pick, 60/30/10 pass).
        switch self {
        case .topShelf: ShelfTheme.topShelf
        case .yardSale: Color(red: 0.86, green: 0.58, blue: 0.50)
        default: nil
        }
    }
}

private extension View {
    /// The Design Ops sidebar: the paper a touch deeper, flat, on every
    /// system (colors round, 29 Nov); the list draws no material of its own.
    @ViewBuilder func sidebarListBackground() -> some View {
        self.scrollContentBackground(.hidden)
    }

    @ViewBuilder func sidebarColumnChrome() -> some View {
        // NavigationSplitView's own divider is zero-width, so draw the line
        // between the columns in the theme's line color.
        self
            .background(ShelfTheme.side.ignoresSafeArea())
            .overlay(alignment: .trailing) {
                Rectangle()
                    .fill(ShelfTheme.line)
                    .frame(width: 1)
                    .ignoresSafeArea()
            }
    }
}

/// "Finding fits: 3 of 11 · inkblock" with Stop, while New Fits or Analyze All
/// Fits runs for every repo under My Repos.
private struct FitsBatchRow: View {
    let batch: ProjectFitsRunner.Batch
    let onStop: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.mini)
            Text("Finding fits: \(min(batch.done + 1, batch.total)) of \(batch.total)"
                 + (batch.current.isEmpty ? "" : " · \(batch.current)"))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            Button("Stop", action: onStop)
                .buttonStyle(.borderless)
                .font(.system(size: 11))
        }
        .padding(.leading, 4)
        .selectionDisabled()
    }
}

/// The sidebar's current selection, for the rows to draw their own look.
private struct SidebarSelectedKey: EnvironmentKey {
    static let defaultValue: ShelfSelection? = nil
}

extension EnvironmentValues {
    var sidebarSelected: ShelfSelection? {
        get { self[SidebarSelectedKey.self] }
        set { self[SidebarSelectedKey.self] = newValue }
    }
}

/// The Design Ops selected row: a soft accent tint (0.18) and the label in
/// the link blue, instead of the system's solid fill with white text, which
/// read poorly on the soft blue (colors round, 29 Nov). The system's own
/// highlight is turned off in MainWindowChromeConfigurator.
private struct SidebarRowLook: ViewModifier {
    let tag: ShelfSelection
    @Environment(\.sidebarSelected) private var selected

    func body(content: Content) -> some View {
        let isSelected = selected == tag
        content
            .foregroundStyle(isSelected ? ShelfTheme.selectedLabel : ShelfTheme.text)
            .listRowBackground(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? ShelfTheme.accent.opacity(0.18) : .clear)
                    .padding(.horizontal, 10)
            )
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension View {
    func sidebarRowLook(_ tag: ShelfSelection) -> some View {
        modifier(SidebarRowLook(tag: tag))
    }
}

/// The sidebar's foot: the owl, the shown part's name ("All" too), the
/// up-down mark, as a menu. A sidebar row's height and inset, over the open foot line (the
/// Design Ops space switch).
private struct SidebarPartMenu: View {
    @Binding var shown: String
    let parts: [String]
    @State private var isHovering = false

    var body: some View {
        VStack(spacing: 0) {
            ColumnHairline(inset: ShelfLayout.splitColumnHeaderHorizontalPadding)
            Menu {
                Picker("Show in the sidebar", selection: $shown) {
                    Text("All").tag(SidebarPart.all)
                    Divider()
                    ForEach(parts, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                HStack(spacing: 8) {
                    ReshelfOwlMark(size: 16)
                        .foregroundStyle(.secondary)
                    // Always names what is shown, All too (Kika, 30 Nov:
                    // "write all that it show all").
                    Text(parts.contains(shown) ? shown : SidebarPart.all)
                        .font(.system(size: ShelfLayout.rowTextSize))
                        .foregroundStyle(ShelfTheme.text)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(ShelfTheme.muted)
                }
                .padding(.horizontal, 6)
                .frame(height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(ShelfTheme.ink.opacity(isHovering ? 0.05 : 0))
                )
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .padding(.horizontal, 10)
            .frame(height: ShelfLayout.columnFootHeight)
            .headerIconHover($isHovering)
            .help("reshelf: what the sidebar shows")
            .accessibilityLabel("Sidebar shows: \(shown == SidebarPart.all ? "All" : shown)")
        }
    }
}

/// A click on the sidebar row that is already picked sends the list back to
/// its top (Kika, 21 Dec, as in Photka). Read from the mouse-down before the
/// sidebar handles it, so the picked row is still the one from before the
/// click; a tap gesture on the rows would get in the way of their selection.
private struct SidebarReclickMonitor: NSViewRepresentable {
    func makeNSView(context: Context) -> MonitorView { MonitorView() }
    func updateNSView(_ view: MonitorView, context: Context) {}

    final class MonitorView: NSView {
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                self?.check(event)
                return event
            }
        }

        private func check(_ event: NSEvent) {
            guard let window, event.window === window, event.clickCount == 1,
                  let table = sidebarTable() else { return }
            let point = table.convert(event.locationInWindow, from: nil)
            guard table.visibleRect.contains(point) else { return }
            let row = table.row(at: point)
            guard row >= 0, table.selectedRowIndexes.contains(row) else { return }
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .scrollListToTop, object: nil)
            }
        }

        /// The sidebar's list: the table in the split view's first pane (on
        /// macOS 26+ the repo table's scroll view runs under the sidebar too).
        private func sidebarTable() -> NSTableView? {
            guard let root = window?.contentView else { return nil }
            var stack: [NSView] = [root]
            var pane: NSView?
            while pane == nil, let view = stack.popLast() {
                if let split = view as? NSSplitView { pane = split.arrangedSubviews.first }
                stack.append(contentsOf: view.subviews)
            }
            guard let pane else { return nil }
            stack = [pane]
            while let view = stack.popLast() {
                if let table = view as? NSTableView { return table }
                stack.append(contentsOf: view.subviews)
            }
            return nil
        }

        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }
}
