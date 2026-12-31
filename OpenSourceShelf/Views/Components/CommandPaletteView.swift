import SwiftUI
import SwiftData
import AppKit

struct CommandPaletteView: View {
    @Binding var isPresented: Bool
    @Binding var searchText: String
    @Binding var selectedProjectID: UUID?
    @Binding var quickCaptureURL: String
    /// Return with typed words searches the whole catalog, as the palette's
    /// matches do: the list goes to All Repos first (review 18 Dec: under a
    /// shelf or folder it landed on "No results").
    var onSearchEverywhere: () -> Void = {}

    @Query(sort: \ToolProject.name) private var allProjects: [ToolProject]
    @State private var query: String = ""
    @FocusState private var isSearchFocused: Bool

    /// Keyboard highlight over the actionable rows (capture row first when
    /// shown, then results). `nil` until the user arrows down — so Return
    /// without arrowing keeps its original meaning (apply as list search),
    /// and Return after arrowing opens the highlighted row.
    @State private var highlightedIndex: Int?

    @State private var dismissMonitors: [Any] = []
    /// Her last searches, newest first (this Mac only, see RecentSearches).
    @State private var recents: [String] = RecentSearches.load()

    var body: some View {
        VStack(spacing: 0) {
            headerRow
            Divider()
            resultsList
        }
        .frame(width: 520, height: 420)
        .onAppear {
            query = ""
            searchIndex = nil
            tagIndex = nil
            // Read again each time the panel opens (review mcode 18).
            recents = RecentSearches.load()
            refilter()
            isSearchFocused = true
            dismissMonitors = [
                NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    switch event.keyCode {
                    case 53: // Escape
                        isPresented = false
                        return nil
                    case 125: // Down arrow — the field keeps focus; we steer the list
                        moveHighlight(1)
                        return nil
                    case 126: // Up arrow
                        moveHighlight(-1)
                        return nil
                    default:
                        return event
                    }
                },
                // Menu-style dismissal: a click anywhere outside the palette's
                // sheet window closes it. A click in the catalog window is
                // swallowed (sheet modality blocks it anyway); one in another
                // reshelf window (Settings, the Guide) still reaches it
                // (review C, F18).
                NSEvent.addLocalMonitorForEvents(
                    matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
                ) { event in
                    if event.window?.isSheet != true {
                        isPresented = false
                        return event.window === ShelfWindowChrome.mainWindow ? nil : event
                    }
                    return event
                }
            ].compactMap { $0 }
        }
        .onDisappear {
            dismissMonitors.forEach(NSEvent.removeMonitor)
            dismissMonitors = []
        }
        .onChange(of: query) {
            refilter()
            highlightedIndex = nil
        }
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
            TextField("Search repos, #tags, or paste a GitHub link", text: $query)
                .tint(ShelfTheme.textBoxTint)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .focused($isSearchFocused)
                .onSubmit { handleSubmit() }
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
    }

    private var resultsList: some View {
        ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(spacing: 0) {
                if isGitHubURL(query) {
                    captureRow
                        .id(Self.captureRowID)
                }

                // Recently searched first, then recently added (Kika, 29 Nov:
                // "i want to see also recently searched").
                let recentRows = shownRecents
                if !recentRows.isEmpty {
                    Section {
                        ForEach(Array(recentRows.enumerated()), id: \.element) { index, text in
                            recentRow(text, isHighlighted: highlightedIndex == index)
                                .id(Self.recentID(text))
                        }
                    } header: {
                        HStack {
                            sectionHeader("Recently Searched")
                            Button("Clear") {
                                RecentSearches.clear()
                                recents = []
                                highlightedIndex = nil
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.trailing, 16)
                            .padding(.top, 10)
                            .padding(.bottom, 4)
                            .help("Forget these searches")
                            .accessibilityLabel("Clear recent searches")
                        }
                    }
                }

                // Tags first (21 Dec): picking one opens its list, where the
                // tag bar narrows it further. A leading # searches tags only.
                let tagRows = tagHits
                let tagOffset = (isGitHubURL(query) ? 1 : 0) + recentRows.count
                if !tagRows.isEmpty {
                    Section {
                        ForEach(Array(tagRows.enumerated()), id: \.element.key) { index, hit in
                            tagRow(hit, isHighlighted: highlightedIndex == index + tagOffset)
                                .id(Self.tagID(hit))
                        }
                    } header: {
                        sectionHeader("Tags")
                    }
                }

                let matches = filteredProjects
                let offset = tagOffset + tagRows.count
                if !matches.isEmpty {
                    Section {
                        ForEach(Array(matches.enumerated()), id: \.element.id) { index, project in
                            // Scroll ids must follow the project, not the position:
                            // a position id ("row 0") made the lazy stack keep
                            // showing the previous list's row after typing.
                            paletteProjectRow(project, isHighlighted: highlightedIndex == index + offset)
                                .id(project.id.uuidString)
                        }
                    } header: {
                        sectionHeader(query.isEmpty ? "Recently Added" : "\(matches.count) result\(matches.count == 1 ? "" : "s")")
                    }
                } else if !query.isEmpty && !isGitHubURL(query) && tagRows.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 20))
                            .foregroundStyle(.secondary.opacity(0.4))
                        Text("No repos match \"\(query)\"")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                }
            }
        }
        .quietScrollBars()
        // The list stops 8 pt above the panel's edge, so no sliver of a
        // next row touches it (look 3).
        .clipped()
        .padding(.bottom, 8)
        .onChange(of: highlightedIndex) {
            if let index = highlightedIndex, let id = scrollID(forRow: index) {
                proxy.scrollTo(id, anchor: nil)
            }
        }
        }
    }

    private var captureRow: some View {
        Button {
            quickCaptureURL = query.trimmingCharacters(in: .whitespaces)
            isPresented = false
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(ShelfTheme.link)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Capture this repo")
                        .font(.system(size: 13, weight: .medium))
                    Text(query.trimmingCharacters(in: .whitespaces))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "return")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(highlightedIndex == 0 ? ShelfTheme.selection : ShelfTheme.accent.opacity(0.08))
    }

    private func paletteProjectRow(_ project: ToolProject, isHighlighted: Bool = false) -> some View {
        Button {
            selectProject(project)
        } label: {
            HStack(spacing: 10) {
                ProjectIcon(project: project)
                VStack(alignment: .leading, spacing: 1) {
                    Text(project.name)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    if !project.shortDescription.isEmpty {
                        Text(GitHubText.clean(project.shortDescription))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if !project.category.isEmpty {
                    Text(project.category)
                        .font(.system(size: 10))
                        .foregroundStyle(ShelfTheme.muted)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(isHighlighted ? ShelfTheme.selection : Color.clear)
    }

    /// One past search: a click runs it again in the field.
    private func recentRow(_ text: String, isHighlighted: Bool) -> some View {
        Button {
            runRecent(text)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 13, weight: .light))
                    .foregroundStyle(.secondary)
                    .frame(width: 28)
                Text(text)
                    .font(.system(size: 13))
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(isHighlighted ? ShelfTheme.selection : Color.clear)
        .accessibilityLabel("Search again: \(text)")
    }

    /// One tag: the sidebar's # icon, its name, how many repos have it.
    private func tagRow(_ hit: TagSearchIndex.Hit, isHighlighted: Bool) -> some View {
        Button {
            openTag(hit)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "number")
                    .font(.system(size: 13, weight: .light))
                    .foregroundStyle(.secondary)
                    .frame(width: 28)
                Text(hit.name)
                    .font(.system(size: 13))
                    .lineLimit(1)
                Spacer()
                Text("\(hit.count)")
                    .font(.system(size: 10))
                    .foregroundStyle(ShelfTheme.muted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(isHighlighted ? ShelfTheme.selection : Color.clear)
        .accessibilityLabel("Tag \(hit.name), \(hit.count) repos")
    }

    /// Opens the tag's list in the catalog, with no list search on top of it.
    private func openTag(_ hit: TagSearchIndex.Hit) {
        let typed = query.trimmingCharacters(in: .whitespaces)
        if !typed.isEmpty { RecentSearches.add(typed) }
        searchText = ""
        NotificationCenter.default.post(name: .selectSidebarTag, object: hit.key)
        isPresented = false
    }

    private static func tagID(_ hit: TagSearchIndex.Hit) -> String { "tag-" + hit.key }

    private func runRecent(_ text: String) {
        query = text
        highlightedIndex = nil
    }

    /// Only with an empty field: once she types, the results take the list.
    private var shownRecents: [String] {
        query.isEmpty ? recents : []
    }

    private static func recentID(_ text: String) -> String { "recent-" + text }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 4)
    }

    /// Worked out once per change of the field (review P2): the body, the
    /// arrow keys and Return all read this stored list.
    @State private var filteredProjects: [ToolProject] = []
    /// Built at the first letter typed after the panel opens (review C, M5),
    /// again after any save while it is open (second look 5).
    @State private var searchIndex: CatalogSearchIndex?
    /// The shelf's tags, built with the search index (21 Dec).
    @State private var tagIndex: TagSearchIndex?
    /// The tags shown above the repos for what is typed.
    @State private var tagHits: [TagSearchIndex.Hit] = []

    private func refilter() {
        let key = TagSearchIndex.key(of: query)
        let tagsOnly = TagSearchIndex.isTagQuery(query)
        guard !query.isEmpty, !isGitHubURL(query), tagsOnly || !key.isEmpty else {
            tagHits = []
            filteredProjects = computeFiltered()
            return
        }
        let index = TagSearchIndex.current(tagIndex, projects: allProjects, revision: CatalogSave.revision)
        tagIndex = index
        tagHits = index.tags(matching: key, limit: tagsOnly ? 6 : 3)
        filteredProjects = tagsOnly ? index.repos(taggedLike: key) : computeFiltered()
    }

    private func computeFiltered() -> [ToolProject] {
        guard !query.isEmpty else {
            // Empty query → the repos you added most recently. Forty, in a list
            // that scrolls (it showed only the eight that fit, Kika 29 Nov).
            return NewestRepos.prefix(allProjects, 40)
        }
        let index = CatalogSearchIndex.current(searchIndex, projects: allProjects, revision: CatalogSave.revision)
        searchIndex = index
        return index.matches(query)
    }

    private static let captureRowID = "capture-row"

    /// The scroll id of the n-th highlightable row (capture row first, when shown).
    private func scrollID(forRow index: Int) -> String? {
        let hasCaptureRow = isGitHubURL(query)
        if hasCaptureRow && index == 0 { return Self.captureRowID }
        let recentRows = shownRecents
        if recentRows.indices.contains(index) { return Self.recentID(recentRows[index]) }
        let tagIndex = index - (hasCaptureRow ? 1 : 0) - recentRows.count
        if tagHits.indices.contains(tagIndex) { return Self.tagID(tagHits[tagIndex]) }
        let projects = filteredProjects
        let projectIndex = tagIndex - tagHits.count
        return projects.indices.contains(projectIndex) ? projects[projectIndex].id.uuidString : nil
    }

    /// One slot per actionable row: the capture row (when the query is a
    /// GitHub URL) followed by the visible results.
    private var highlightableCount: Int {
        (isGitHubURL(query) ? 1 : 0) + shownRecents.count + tagHits.count + filteredProjects.count
    }

    private func moveHighlight(_ delta: Int) {
        let count = highlightableCount
        guard count > 0 else { return }
        guard let current = highlightedIndex else {
            // First Down enters the list at the top; Up from the field is a no-op.
            if delta > 0 { highlightedIndex = 0 }
            return
        }
        highlightedIndex = min(max(current + delta, 0), count - 1)
    }

    /// Opens the highlighted row. Returns false when nothing is highlighted so
    /// Return can fall through to its original meaning.
    private func activateHighlighted() -> Bool {
        guard let index = highlightedIndex else { return false }
        let hasCaptureRow = isGitHubURL(query)
        if hasCaptureRow && index == 0 {
            quickCaptureURL = query.trimmingCharacters(in: .whitespaces)
            isPresented = false
            return true
        }
        let recentRows = shownRecents
        if recentRows.indices.contains(index) {
            runRecent(recentRows[index])
            return true
        }
        let tagIndex = index - (hasCaptureRow ? 1 : 0) - recentRows.count
        if tagHits.indices.contains(tagIndex) {
            openTag(tagHits[tagIndex])
            return true
        }
        let projects = filteredProjects
        let projectIndex = tagIndex - tagHits.count
        guard projects.indices.contains(projectIndex) else { return false }
        selectProject(projects[projectIndex])
        return true
    }

    private func handleSubmit() {
        if activateHighlighted() { return }

        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }

        // "#swift" and Return: the best matching tag's list. The list's own
        // search does not read #, so it never gets "#swift".
        if TagSearchIndex.isTagQuery(trimmed) {
            if let first = tagHits.first { openTag(first) }
            return
        }

        if isGitHubURL(trimmed) {
            quickCaptureURL = trimmed
            isPresented = false
        } else {
            RecentSearches.add(trimmed)
            onSearchEverywhere()
            searchText = trimmed
            isPresented = false
        }
    }

    private func selectProject(_ project: ToolProject) {
        // A pick from typed results counts as that search.
        let typed = query.trimmingCharacters(in: .whitespaces)
        if !typed.isEmpty, !isGitHubURL(typed) { RecentSearches.add(typed) }
        selectedProjectID = project.id
        isPresented = false
    }
}

private func isGitHubURL(_ text: String) -> Bool {
    GitHubRepositoryURL.ownerAndRepo(from: text) != nil
}
