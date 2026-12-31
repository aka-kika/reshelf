import SwiftUI
import SwiftData
import AppKit

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var settings: AppSettings

    // Inspector section ordering
    @State private var sectionOrder: [InspectorSection] = InspectorSection.allCases

    // Appearance (light / dark / system)
    @AppStorage(AppearanceMode.storageKey) private var appearanceMode: AppearanceMode = .system
    @AppStorage(ScrollBars.storageKey) private var showScrollBars = false
    @AppStorage(CaptureAssist.storageKey) private var captureAssistEnabled = true
    @AppStorage(CaptureAssist.autoGenerateKey) private var captureAutoGenerate = true
    @AppStorage(LicenseInfo.warnStorageKey) private var warnOnStrictLicense = true
    @AppStorage(SidebarTagRanking.modeKey) private var sidebarTagsMode: SidebarTagRanking.Mode = .top
    /// Read so the Sidebar list redraws when the layout is saved.
    @AppStorage(SidebarLayout.storageKey) private var sidebarLayoutJSON = ""
    @AppStorage(ListColumnLayout.storageKey) private var listColumnsJSON = ""

    // Settings > Fits (Project fits, round 2)
    @AppStorage(FitScorer.limitKey) private var fitsLimit = FitScorer.defaultLimit
    @AppStorage(FitFilters.sameLanguageKey) private var fitsSameLanguage = false
    @AppStorage(FitFilters.updatedKey) private var fitsUpdated = FitFilters.Updated.any.rawValue
    @AppStorage(FitFilters.hideStrongCopyleftKey) private var fitsHideCopyleft = false
    @AppStorage(FitFilters.hideArchivedKey) private var fitsHideArchived = false
    @Query(sort: \MyRepo.sortIndex) private var myRepos: [MyRepo]
    /// The open tab; My Repos' heading > Filter opens Settings on "fits".
    @AppStorage(SettingsView.tabKey) private var selectedTab = "general"
    static let tabKey = "reshelf.settings.tab"
    static let windowSize = CGSize(width: 480, height: 540)
    static let paneWidth: CGFloat = 480
    /// The title bar's real height, measured from the window (macOS gives a
    /// Settings window's unified bar more than 52), so the whole is 540.
    @State private var titleBarHeight: CGFloat = 52
    static let tabs: [SettingsStrip.Tab] = [
        .init(id: "general", title: "General", symbol: "gearshape"),
        .init(id: "capture", title: "Capture", symbol: "tray.and.arrow.down"),
        // The Git logomark, as All Repos in the sidebar (Kika, 21 Dec).
        .init(id: "library", title: "Library", symbol: GitLogomarkIcon.assetName),
        .init(id: "layout", title: "Layout", symbol: "sidebar.squares.left"),
        .init(id: "fits", title: "Fits", symbol: "line.3.horizontal.decrease.circle"),
        .init(id: "about", title: "About", symbol: "info.circle"),
    ]

    // Capture Assist backfill of entries without use cases
    @State private var isBackfilling = false
    @State private var backfillStatus = ""

    // GitHub token (Keychain-backed; the field is only ever a new value to save)
    @State private var githubTokenText = ""
    @State private var githubTokenStored = false
    @State private var githubTokenStatus = ""
    @State private var isCheckingGitHubToken = false
    @State private var showsAcknowledgements = false

    // Agent skill install feedback
    @State private var skillInstallStatus = ""
    @State private var skillSaveStatus = ""
    @State private var isFillingLastUpdated = false
    /// Settings > Layout's list on show.
    @State private var layoutPart = "Sidebar"
    @State private var lastUpdatedFillStatus = ""

    // Mirrors Sparkle's own preference; the updater stays the source of truth.
    @State private var autoCheckForUpdates = UpdaterService.shared.automaticallyChecksForUpdates
    @ObservedObject private var updater = UpdaterService.shared

    // Repository clone location (empty = default ~/reshelf/repos)
    @AppStorage(CloneLocation.storageKey) private var cloneRootPath: String = ""
    // Set when the folder changed and the old one still holds clones.
    @State private var cloneFolderNotice: String?
    /// Bumped by each clone folder change; an older count is dropped.
    @State private var cloneFolderCount = 0

    init() {
        self._settings = State(initialValue: AppSettings())
    }

    var body: some View {
        // Design Ops, Settings (Kika's pick, 29 Nov): one 480 x 540 window for
        // every tab, the tab's name on the traffic lights' line, a strip of
        // 72 x 44 tabs with a soft grey selection, then the page.
        VStack(spacing: 0) {
            SettingsStrip(selection: $selectedTab, tabs: Self.tabs)
            Group {
                switch selectedTab {
                case "capture": captureTab
                case "library": libraryTab
                case "layout": layoutTab
                case "fits": fitsTab
                case "about": aboutTab
                default: generalTab
                }
            }
            .frame(width: Self.paneWidth)
            .frame(maxHeight: .infinity)
        }
        // 540 in all: the 52 pt title bar (the tab's name on the traffic
        // lights' line), then the strip and the page.
        .frame(width: Self.windowSize.width,
               height: Self.windowSize.height - titleBarHeight)
        .background(ShelfTheme.paper.ignoresSafeArea())
        .onAppear {
            // A tab from an older version ("guide") falls back to General,
            // with its button lit (review O5).
            if !Self.tabs.contains(where: { $0.id == selectedTab }) { selectedTab = "general" }
        }
        .background(SettingsWindowChrome(title: Self.tabs.first { $0.id == selectedTab }?.title ?? "General",
                                         onTitleBarHeight: { titleBarHeight = $0 }))
        .onAppear {
            settings = AppSettings.current(in: modelContext)
            sectionOrder = settings.inspectorSectionOrder
            githubTokenStored = GitHubAuth.hasToken
        }
    }

    /// Reads each cloned repo's last commit date off disk. Fill-only: entries
    /// that already have a date (from GitHub, which is more authoritative than a
    /// possibly-stale local checkout) are left alone.
    private func fillLastUpdatedFromClones() {
        isFillingLastUpdated = true
        lastUpdatedFillStatus = ""
        Task { @MainActor in
            let result = await LastUpdatedBackfillService.backfillFromClones(in: modelContext)
            isFillingLastUpdated = false
            if result.filled == 0 && result.skippedNotCloned == 0 && result.failed == 0 {
                lastUpdatedFillStatus = "Every entry already has a date."
            } else {
                var parts = ["Filled \(result.filled)"]
                if result.skippedNotCloned > 0 { parts.append("\(result.skippedNotCloned) not cloned") }
                if result.failed > 0 { parts.append("\(result.failed) unreadable") }
                lastUpdatedFillStatus = parts.joined(separator: " · ")
            }
        }
    }

    /// Fills use cases (plus empty notes/tags) for every entry that has none,
    /// one at a time on the on-device model. Fill-only, hand-edited data is safe.
    private func backfillMissingUseCases() {
        let candidates = CaptureAssistService.projectsMissingUseCases(in: modelContext)
        guard !candidates.isEmpty else {
            backfillStatus = "All entries already have use cases."
            return
        }
        isBackfilling = true
        backfillStatus = "0 of \(candidates.count)…"
        Task {
            var filled = 0
            for (index, project) in candidates.enumerated() {
                if await CaptureAssistService.fillIfNeeded(project, context: modelContext) {
                    filled += 1
                }
                backfillStatus = "\(index + 1) of \(candidates.count)…"
            }
            isBackfilling = false
            backfillStatus = "Done — filled \(filled) of \(candidates.count) entries."
        }
    }

    // MARK: - Tabs
    //
    // Layout follows Kika's settings spec: no boxes (the window is the surface),
    // a label on the left with its control on the right, one short line of help,
    // and one hairline between sections.

    /// How reshelf looks and what it warns about.
    private var generalTab: some View {
        SettingsPage {
            SettingsSection("Appearance") {
                SettingsRow("Theme") {
                    Picker("Theme", selection: $appearanceMode) {
                        ForEach(AppearanceMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                SettingsRow("Scroll bars", detail: "Off: lists scroll without a bar.") {
                    Toggle("Show scroll bars", isOn: $showScrollBars)
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .accessibilityLabel("Show scroll bars")
                }
                SettingsRow("Sidebar tags", detail: "Which tags the sidebar lists.") {
                    // A menu, like Fits > Updated: a wide two-way switch
                    // squeezed the words beside it into three lines.
                    Picker("Sidebar tags", selection: $sidebarTagsMode) {
                        Text("Most used").tag(SidebarTagRanking.Mode.top)
                        Text("Recently added").tag(SidebarTagRanking.Mode.recent)
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
            SettingsDivider()
            SettingsSection("Licenses") {
                SettingsRow("License warnings",
                            detail: "The caution box in the inspector. The license line and the question before a clone always show.") {
                    Toggle("License warnings", isOn: $warnOnStrictLicense)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
            }
        }
    }

    /// Getting a repo onto the shelf, and the on-device model that fills it in.
    private var aiAvailable: Bool { AppleIntelligenceService.availability.isAvailable }

    private var captureTab: some View {
        SettingsPage {
            SettingsSection("Capture Assist") {
                SettingsRow("Fill details with Apple Intelligence",
                            detail: AppleIntelligenceService.availability.isAvailable
                                ? "On-device. Nothing leaves this Mac."
                                : AppleIntelligenceService.availability.label) {
                    // Off and greyed when the Mac cannot run it; the line
                    // above says why. The saved choice stays for a Mac that can.
                    Toggle("Fill details", isOn: aiAvailable ? $captureAssistEnabled : .constant(false))
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                // The whole row reads unavailable, label and switch (look 3);
                // the reason line keeps its level.
                .disabled(!aiAvailable)
                SettingsRow("Fill right after each capture") {
                    Toggle("Fill right after each capture",
                           isOn: aiAvailable ? $captureAutoGenerate : .constant(false))
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                .disabled(!aiAvailable || !captureAssistEnabled)
                SettingsRow("Repos without use cases",
                            detail: !aiAvailable ? "Needs Apple Intelligence on this Mac."
                                : (backfillStatus.isEmpty ? "Fill them in now. Your own text is never changed." : backfillStatus)) {
                    Button(isBackfilling ? "Filling…" : "Fill") { backfillMissingUseCases() }
                        .disabled(isBackfilling)
                }
                .disabled(!aiAvailable || !captureAssistEnabled)
            }
            SettingsDivider()
            SettingsSection("GitHub") {
                SettingsRow("Access token", detail: githubTokenDetail) {
                    if githubTokenStored {
                        HStack(spacing: 8) {
                            Button(isCheckingGitHubToken ? "Testing…" : "Test") { checkGitHubToken() }
                                .disabled(isCheckingGitHubToken)
                            Button("Remove") { removeGitHubToken() }
                        }
                    }
                }
                HStack(spacing: 8) {
                    SecureField(githubTokenStored ? "Paste a new token to replace it"
                                                  : "Paste a personal access token",
                                text: $githubTokenText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { saveGitHubToken() }
                    Button("Save") { saveGitHubToken() }
                        .disabled(githubTokenText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                VStack(alignment: .leading, spacing: 4) {
                    // GitHub's fine-grained token page, filled in: read-only
                    // contents, one year. The classic page's "repo" box gives
                    // full control of private repos. Which repos cannot be
                    // filled in by a link.
                    Link("Create a read-only token on GitHub",
                         destination: URL(string: "https://github.com/settings/personal-access-tokens/new?name=reshelf&contents=read&expires_in=365")!)
                        .foregroundStyle(ShelfTheme.link)
                    Text("There, set Repository access to All repositories to include your private ones.")
                        .foregroundStyle(.secondary)
                }
                .font(.system(size: 11))
            }
        }
    }

    private var githubTokenDetail: String {
        if !githubTokenStatus.isEmpty { return githubTokenStatus }
        return githubTokenStored
            ? "Saved in your Keychain."
            : "Optional. Raises GitHub's limit from 60 to 5,000 requests an hour, and lets My Repos list your private repos (it needs read access to their contents)."
    }

    /// Where clones live, last updated dates, and the agent skill.
    private var libraryTab: some View {
        SettingsPage {
            SettingsSection("Clones") {
                SettingsRow("Clone folder", detail: "New clones go in a folder per category.") {
                    HStack(spacing: 8) {
                        if CloneLocation.isCustom {
                            Button("Reset") { cloneRootPath = "" }
                                .help("Use the default location (~/reshelf/repos)")
                        }
                        Button("Choose…") { chooseCloneFolder() }
                    }
                }
                Text((CloneLocation.rootURL.path as NSString).abbreviatingWithTildeInPath)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .help(CloneLocation.rootURL.path)
                    .onChange(of: cloneRootPath) { oldPath, _ in cloneFolderChanged(from: oldPath) }
                if let cloneFolderNotice {
                    Text(cloneFolderNotice)
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SettingsRow("Last updated dates",
                            detail: lastUpdatedFillStatus.isEmpty ? "Read from each clone's last commit. Offline." : lastUpdatedFillStatus) {
                    Button(isFillingLastUpdated ? "Reading…" : "Read from Clones") { fillLastUpdatedFromClones() }
                        .disabled(isFillingLastUpdated)
                }
            }
            SettingsDivider()
            SettingsSection("Agent Skill") {
                SettingsRow("reshelf skill for Claude Code",
                            detail: skillInstallStatus.isEmpty ? "Lets your agent use your shelf. Install again after updates." : skillInstallStatus) {
                    Button("Install") { installReshelfSkill() }
                }
                // For agents other than Claude Code (Kika, 12 Dec: "maybe add
                // also the skill to download in settings just incase").
                SettingsRow("reshelf skill for other agents",
                            detail: skillSaveStatus.isEmpty ? "Saved where you pick. Point your agent at SKILL.md." : skillSaveStatus) {
                    Button("Save Copy…") { saveReshelfSkillCopy() }
                }
            }
        }
    }

    /// The show, hide and reorder lists: the sidebar's sections, the repo
    /// table's columns (21 Dec) and the inspector's, left to right as in the
    /// window. One at a time, picked on top, so each fits the page without
    /// scrolling (the settings polish, 21 Dec: the Inspector list sat below
    /// the fold).
    private var layoutTab: some View {
        SettingsPage {
            Picker("Part", selection: $layoutPart) {
                ForEach(Self.layoutParts, id: \.self) { Text($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: .infinity)
            .padding(.bottom, 18)
            switch layoutPart {
            case "List": listLayoutSection
            case "Inspector": inspectorLayoutSection
            default: sidebarLayoutSection
            }
        }
    }

    static let layoutParts = ["Sidebar", "List", "Inspector"]

    @ViewBuilder
    private var sidebarLayoutSection: some View {
            SettingsSection("Sidebar sections", detail: "Show or hide each. Drag to reorder.") {
                let layout = sidebarLayoutJSON.isEmpty ? SidebarLayout() : SidebarLayout.current()
                ReorderableSectionList(
                    items: layout.order.map { name in
                        .init(id: name, title: name, icon: Self.sidebarIcon(name),
                              usesGitHubMark: name == "My Repos",
                              canHide: !SidebarLayout.alwaysShown.contains(name))
                    },
                    isVisible: { !layout.hidden.contains($0) },
                    setVisible: { name, visible in
                        var next = layout
                        next.hidden.removeAll { $0 == name }
                        if !visible { next.hidden.append(name) }
                        next.save()
                    },
                    move: { dropped, onto in
                        var next = layout
                        guard let from = next.order.firstIndex(of: dropped),
                              let to = next.order.firstIndex(of: onto) else { return }
                        next.order.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
                        next.save()
                    })
                if !layout.isDefault {
                    Button("Reset to Default") { SidebarLayout().save() }
                        .controlSize(.small)
                }
            }
    }

    @ViewBuilder
    private var listLayoutSection: some View {
            SettingsSection("List columns", detail: "Show or hide each. Drag to reorder.") {
                if #available(macOS 14.4, *) {
                    let columns = ListColumnLayout.decode(listColumnsJSON)
                    ReorderableSectionList(
                        items: columns.order.compactMap(ListColumn.init(rawValue:)).map { column in
                            .init(id: column.rawValue, title: column.title, icon: column.icon,
                                  canHide: !ListColumnLayout.alwaysShown.contains(column.rawValue))
                        },
                        isVisible: { !columns.hidden.contains($0) },
                        setVisible: { name, visible in
                            var next = columns
                            next.hidden.removeAll { $0 == name }
                            if !visible { next.hidden.append(name) }
                            next.save()
                        },
                        move: { dropped, onto in
                            var next = columns
                            guard let from = next.order.firstIndex(of: dropped),
                                  let to = next.order.firstIndex(of: onto) else { return }
                            next.order.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
                            next.save()
                        })
                    if !columns.isDefault {
                        Button("Reset to Default") { ListColumnLayout().save() }
                            .controlSize(.small)
                    }
                } else {
                    Text("Needs macOS 14.4 or later. Every column shows.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
    }

    @ViewBuilder
    private var inspectorLayoutSection: some View {
            SettingsSection("Inspector sections", detail: "Show or hide each. Drag to reorder.") {
                ReorderableSectionList(
                    items: sectionOrder.map { .init(id: $0.rawValue, title: $0.displayName, icon: $0.icon) },
                    isVisible: { id in InspectorSection(rawValue: id).map { settings.isVisible($0) } ?? true },
                    setVisible: { id, value in
                        guard let section = InspectorSection(rawValue: id) else { return }
                        settings.setVisible(section, value)
                        CatalogSave.save(modelContext)
                    },
                    move: { droppedID, ontoID in
                        guard let dropped = InspectorSection(rawValue: droppedID),
                              let onto = InspectorSection(rawValue: ontoID),
                              let fromIndex = sectionOrder.firstIndex(of: dropped),
                              let toIndex = sectionOrder.firstIndex(of: onto) else { return }
                        sectionOrder.move(fromOffsets: IndexSet(integer: fromIndex),
                                          toOffset: toIndex > fromIndex ? toIndex + 1 : toIndex)
                        settings.inspectorSectionOrder = sectionOrder
                        CatalogSave.save(modelContext)
                    })
            }
    }

    /// How Find Fits picks for every repo under My Repos (Kika, round 2).
    private var fitsTab: some View {
        SettingsPage {
            SettingsSection("Main filter",
                            detail: "A fit is a repo on your shelf that matches one of your own repos. These filters apply to all of them, unless one has its own.") {
                FitSettingsForm(settings: mainFitSettingsBinding)
            }
            SettingsDivider()
            SettingsSection("Repos with their own filter",
                            detail: "Right-click a repo under My Repos, then Filter.") {
                let own = myRepos.filter(\.hasOwnFitSettings)
                if own.isEmpty {
                    Text("None. Every repo uses the main filter.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(own) { repo in
                        SettingsRow(repo.displayName,
                                    detail: FitSettings.decode(repo.fitSettingsJSON)?.summary ?? "") {
                            Button("Reset") {
                                ProjectFitsService.setOwnSettings(nil, for: repo.id, in: modelContext)
                            }
                            .help("Use the main filter again")
                        }
                    }
                }
            }
        }
    }

    static func sidebarIcon(_ name: String) -> String {
        switch name {
        case "Library": return GitLogomarkIcon.assetName
        case "Folders": return "folder"
        case "Categories": return "square.stack.3d.up"
        case "Tags": return "number"
        default: return "circle"
        }
    }

    /// Settings > Fits' main filter, read and written through @AppStorage.
    private var mainFitSettingsBinding: Binding<FitSettings> {
        Binding(
            get: {
                FitSettings(filters: FitFilters(sameLanguage: fitsSameLanguage,
                                                updated: FitFilters.Updated(rawValue: fitsUpdated) ?? .any,
                                                hideStrongCopyleft: fitsHideCopyleft, hideArchived: fitsHideArchived),
                            limit: FitScorer.limitChoices.contains(fitsLimit) ? fitsLimit : FitScorer.defaultLimit)
            },
            set: { value in
                fitsLimit = value.limit
                fitsSameLanguage = value.filters.sameLanguage
                fitsUpdated = value.filters.updated.rawValue
                fitsHideCopyleft = value.filters.hideStrongCopyleft
                fitsHideArchived = value.filters.hideArchived
            })
    }

    /// Copies the bundled reshelf skill folder to ~/.claude/skills/reshelf.
    /// An existing install is moved to the Trash (recoverable) before the copy.
    private func installReshelfSkill() {
        guard let source = Bundle.main.url(forResource: "reshelf-skill", withExtension: nil) else {
            skillInstallStatus = "Skill files are missing from this build."
            return
        }
        let fm = FileManager.default
        let skillsDir = fm.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/skills", isDirectory: true)
        let destination = skillsDir.appendingPathComponent("reshelf", isDirectory: true)
        // A symlink means the user keeps their own copy elsewhere (e.g. a skills
        // collection); replacing it with a folder would silently fork it.
        if (try? fm.destinationOfSymbolicLink(atPath: destination.path)) != nil {
            skillInstallStatus = "~/.claude/skills/reshelf is a link to your own copy; left it alone."
            return
        }
        do {
            try fm.createDirectory(at: skillsDir, withIntermediateDirectories: true)
            if fm.fileExists(atPath: destination.path) {
                try fm.trashItem(at: destination, resultingItemURL: nil)
            }
            try fm.copyItem(at: source, to: destination)
            // reshelf-catalog and reshelf-collector were folded into this skill in
            // 1.12; leaving them installed makes agents pick the old workflow.
            for retired in ["reshelf-catalog", "reshelf-collector"] {
                let old = skillsDir.appendingPathComponent(retired, isDirectory: true)
                if fm.fileExists(atPath: old.path) || (try? fm.destinationOfSymbolicLink(atPath: old.path)) != nil {
                    try? fm.trashItem(at: old, resultingItemURL: nil)
                }
            }
            skillInstallStatus = "Installed to ~/.claude/skills/reshelf"
            NSWorkspace.shared.activateFileViewerSelecting([destination])
        } catch {
            skillInstallStatus = "Install failed: \(error.localizedDescription)"
        }
    }

    /// Saves a copy of the bundled skill folder (SKILL.md, README.md and its
    /// scripts) as "reshelf" in a folder the user picks; never replaces one.
    /// The copy's SKILL.md gets its own scripts path, since the bundled one
    /// names Claude Code's install folder.
    private func saveReshelfSkillCopy() {
        guard let source = Bundle.main.url(forResource: "reshelf-skill", withExtension: nil) else {
            skillSaveStatus = "Skill files are missing from this build."
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Save Here"
        panel.message = "Pick a folder. The skill is saved in it as a folder named reshelf."
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let fm = FileManager.default
        var destination = folder.appendingPathComponent("reshelf", isDirectory: true)
        var n = 2
        while fm.fileExists(atPath: destination.path) {
            destination = folder.appendingPathComponent("reshelf-\(n)", isDirectory: true)
            n += 1
        }
        do {
            try fm.copyItem(at: source, to: destination)
            try SkillCopyPath.pointScripts(ofSkillAt: destination)
            skillSaveStatus = "Saved to \((destination.path as NSString).abbreviatingWithTildeInPath)"
            NSWorkspace.shared.activateFileViewerSelecting([destination])
        } catch {
            skillSaveStatus = "Save failed: \(error.localizedDescription)"
        }
    }

    // MARK: - About tab
    //
    // Same shape as Kika's other apps (mcpock, Vera): icon, name, version, one
    // line of what it does, update controls, "Made by Kika" and three icon-only
    // links, then the copyright.

    /// Her sites first, then her accounts. A private build may add one more
    /// site after the first (an "extra credit link"): it comes from a file
    /// that only `bash scripts/release.sh --private` copies into
    /// the app, from the git-ignored Private/ folder. Public builds and the
    /// public source hold no trace of it (scripts/check-public.sh).
    private static var aboutLinks: [AboutLink] {
        var links = baseLinks
        if let extra = ExtraCreditLink.load() { links.insert(extra, at: 1) }
        return links
    }

    private static let baseLinks: [AboutLink] = [
        AboutLink(name: "akakika.com", icon: "social-globe", url: "https://akakika.com"),
        AboutLink(name: "X (@akakikaaa)", icon: "social-x", url: "https://x.com/akakikaaa"),
        AboutLink(name: "GitHub (aka-kika/reshelf)", icon: "social-github", url: "https://github.com/aka-kika/reshelf"),
    ]

    private var aboutTab: some View {
        // One block, centered, so the room above the icon and under the
        // footer is the same (look 3); gaps from the manual's About tab.
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            VStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 96, height: 96)
                    .accessibilityHidden(true)
                Text("reshelf")
                    .font(.system(size: 20, weight: .semibold))
                Text("Version \(appVersionString)")
                    .font(.system(size: 11))
                    .foregroundStyle(ShelfTheme.muted)
                    .textSelection(.enabled)
                // One line (the manual's about.tagline), body size.
                Text("A local-first shelf for the open-source repos you want to remember.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 424)
                    .padding(.top, 4)
            }

            VStack(spacing: 14) {
                Button("Check for Updates") { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates)
                // A switch, like every other on/off in Settings (look 3).
                HStack(spacing: 8) {
                    Text("Automatically check for updates")
                        .font(.system(size: 11))
                        .foregroundStyle(ShelfTheme.muted)
                    Toggle("Automatically check for updates", isOn: $autoCheckForUpdates)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .labelsHidden()
                }
                .onChange(of: autoCheckForUpdates) { _, newValue in
                    UpdaterService.shared.automaticallyChecksForUpdates = newValue
                }
            }
            .padding(.top, 22)

            VStack(spacing: 10) {
                Text("Made by Kika")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.6)
                    .textCase(.uppercase)
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    ForEach(Self.aboutLinks) { link in
                        AboutLinkButton(link: link)
                    }
                }
            }
            .padding(.top, 28)

            HStack(spacing: 4) {
                Text("© 2026 AKAKIKA.COM · MIT License ·")
                    .foregroundStyle(ShelfTheme.muted)
                Button("Acknowledgements") { showsAcknowledgements = true }
                    .buttonStyle(.plain)
                    .foregroundStyle(ShelfTheme.link)
                    .help("The open-source work in reshelf, with its licenses")
            }
            .font(.system(size: 10))
            .tracking(0.4)
            .padding(.top, 20)
            .sheet(isPresented: $showsAcknowledgements) { AcknowledgementsSheet() }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        // The room under the strip (432 pt), never a fixed 440 that pushed
        // the strip 8 pt up on this one tab (look 3).
        .frame(maxHeight: .infinity)
    }

    private var appVersionString: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return build.isEmpty || build == version ? version : "\(version) (\(build))"
    }

    // MARK: - Actions

    /// Present a native folder picker and store the chosen path. The user selects
    /// the folder themselves in the panel; we only persist their choice.
    private func chooseCloneFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.message = "Choose a folder for cloned repos"
        panel.directoryURL = CloneLocation.rootURL
        if panel.runModal() == .OK, let url = panel.url {
            cloneRootPath = url.path
        }
    }

    /// reshelf only sees clones in the current folder and never moves them, so
    /// clones left in the old one would quietly show as not cloned (and Clone
    /// would download them again). Say so, with how many and where.
    private func cloneFolderChanged(from oldPath: String) {
        cloneFolderCount += 1
        let token = cloneFolderCount
        CatalogCloneService.invalidateCloneIndex()
        AppRefreshBus.emit(.catalogStateUpdated)
        let oldRoot = CloneLocation.rootURL(forStoredPath: oldPath)
        guard oldRoot.standardizedFileURL.path != CloneLocation.rootURL.standardizedFileURL.path else {
            cloneFolderNotice = nil
            return
        }
        // Counted off the main thread: a big or network folder took seconds
        // (review C, F19). A newer change wins over an older count.
        Task {
            let left = await Task.detached(priority: .userInitiated) {
                CatalogCloneService.countClonesLeft(in: oldRoot)
            }.value
            guard token == cloneFolderCount else { return }
            guard left > 0 else {
                cloneFolderNotice = nil
                return
            }
            let clones = left == 1 ? "1 clone stays" : "\(left) clones stay"
            cloneFolderNotice = "\(clones) in \(oldRoot.path). reshelf doesn't move them and only sees clones in the folder above, so they show as not cloned. Move the category folders over yourself, or switch back."
        }
    }

    /// Saves the entered token to the Keychain and immediately verifies it
    /// against GitHub's /rate_limit endpoint (which doesn't count against quota).
    private func saveGitHubToken() {
        let trimmed = githubTokenText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            try GitHubAuth.setToken(trimmed)
        } catch {
            // Keep the typed token in the field so a retry needs no re-paste.
            githubTokenStatus = error.localizedDescription
            return
        }
        githubTokenText = ""
        githubTokenStored = true
        githubTokenStatus = "Saved."
        checkGitHubToken()
    }

    private func removeGitHubToken() {
        do {
            try GitHubAuth.removeToken()
        } catch {
            githubTokenStatus = error.localizedDescription
            return
        }
        githubTokenText = ""
        githubTokenStored = false
        githubTokenStatus = "Removed."
    }

    private func checkGitHubToken() {
        isCheckingGitHubToken = true
        Task {
            let result = await GitHubAuth.checkToken()
            await MainActor.run {
                isCheckingGitHubToken = false
                switch result {
                case let .working(limitPerHour):
                    let formatted = limitPerHour.formatted()
                    githubTokenStatus = "Working — \(formatted) requests/hour."
                case .rejected:
                    githubTokenStatus = "GitHub rejected this token — check it hasn't expired."
                case let .failed(detail):
                    githubTokenStatus = "Couldn't verify: \(detail)"
                }
            }
        }
    }

}

// MARK: - Settings building blocks
//
// Semantic colors (.primary / .secondary) and ShelfTheme, so both appearances work.

/// A tab page with the shared margins. Every tab has the same size (Design
/// Ops, Settings: one size for every tab); a long one scrolls inside it.
private struct SettingsPage<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .padding(.horizontal, 28)
            .padding(.top, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .quietScrollBars()
        // The page ends 20 pt (space.panel) above the window's edge, so a long
        // tab never runs its last row into the edge (look 3: Layout, Guide).
        .clipped()
        .padding(.bottom, 20)
    }
}

/// The Settings window's top: the tab's name on the traffic lights' line,
/// then one 72 x 44 button per tab (16 pt regular icon, soft grey when picked).
struct SettingsStrip: View {
    struct Tab: Identifiable {
        let id: String
        let title: String
        let symbol: String
    }

    @Binding var selection: String
    let tabs: [Tab]

    var body: some View {
        // Under the title bar: the strip of tabs and the room under them.
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(tabs) { tab in
                    SettingsStripButton(tab: tab, isSelected: tab.id == selection) {
                        selection = tab.id
                    }
                }
            }
            // The same room under the tabs as over them (look 2: the strip sat
            // tight on its line).
            .padding(.bottom, 8)
            Spacer(minLength: 0)
            ColumnHairline()
        }
        .frame(height: 56)
    }
}

private struct SettingsStripButton: View {
    let tab: SettingsStrip.Tab
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Group {
                    if tab.symbol == GitLogomarkIcon.assetName {
                        GitLogomarkIcon(size: 16)
                    } else {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 16, weight: .regular))
                    }
                }
                .frame(height: 20)
                Text(tab.title)
                    .font(.system(size: 11))
            }
            .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(isHovering ? 0.72 : 0.6))
            .frame(width: 72, height: 44)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(isSelected ? 0.085 : (isHovering ? 0.05 : 0)))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .headerIconHover($isHovering)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The Settings window like every other (Design Ops): an empty unified
/// toolbar so macOS puts the traffic lights at 26, 26 and the tab's name on
/// their line. Hangs off viewDidMoveToWindow (see
/// MainWindowChromeConfigurator: updateNSView is not called again there).
private struct SettingsWindowChrome: NSViewRepresentable {
    let title: String
    var onTitleBarHeight: (CGFloat) -> Void = { _ in }

    func makeNSView(context: Context) -> ChromeView {
        let view = ChromeView()
        view.onTitleBarHeight = onTitleBarHeight
        return view
    }

    func updateNSView(_ view: ChromeView, context: Context) {
        view.title = title
        view.window?.title = title
    }

    final class ChromeView: NSView {
        var title = "General"
        var onTitleBarHeight: (CGFloat) -> Void = { _ in }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.title = title
            window.titleVisibility = .visible
            window.titlebarAppearsTransparent = true
            if window.toolbar == nil {
                window.toolbar = NSToolbar(identifier: "reshelf.settings")
            }
            window.toolbarStyle = .unified
            window.titlebarSeparatorStyle = .none
            window.backgroundColor = ShelfTheme.paperNS
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                // One surface: the bar's own backdrop drew a lighter band.
                if let frameView = window.contentView?.superview {
                    Self.hideTitlebarBackdrops(in: frameView)
                }
                let bar = window.frame.height - window.contentLayoutRect.height
                if bar > 20 { self.onTitleBarHeight(bar) }
            }
        }

        private static func hideTitlebarBackdrops(in view: NSView) {
            for sub in view.subviews {
                let name = String(describing: type(of: sub))
                if name.contains("NSTitlebarBackgroundView") || name == "NSScrollPocket" {
                    sub.isHidden = true
                } else {
                    hideTitlebarBackdrops(in: sub)
                }
            }
        }
    }
}

/// A quiet section title, optional one-line help, then its rows.
private struct SettingsSection<Content: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder var content: Content

    init(_ title: String, detail: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.detail = detail
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                if let detail {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Label (and one short line of help) on the left, the control on the right.
private struct SettingsRow<Control: View>: View {
    let label: String
    var detail: String?
    @ViewBuilder var control: Control

    init(_ label: String, detail: String? = nil, @ViewBuilder control: () -> Control) {
        self.label = label
        self.detail = detail
        self.control = control()
    }

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label)
                    .font(.system(size: 13))
                    // A row that cannot be used dims its label like its control.
                    .foregroundStyle(isEnabled ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                if let detail {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control
                .controlSize(.regular)
        }
    }
}

/// The one hairline between sections.
private struct SettingsDivider: View {
    var body: some View {
        Divider().padding(.vertical, 14)
    }
}

/// One line of the Guide: a symbol, key combo or step number, then a
/// bold term and a short explanation.
private struct GuideRow: View {
    enum Lead { case symbol(String, Color?), keys(String), step(Int), owl }

    let lead: Lead
    let title: String
    let text: String

    init(symbol: String, tint: Color?, title: String, text: String) {
        lead = .symbol(symbol, tint); self.title = title; self.text = text
    }

    init(keys: String, title: String, text: String) {
        lead = .keys(keys); self.title = title; self.text = text
    }

    init(step: Int, title: String, text: String) {
        lead = .step(step); self.title = title; self.text = text
    }

    /// The Reshelfed owl: a drawn mark, not an SF Symbol.
    init(owlTitle title: String, text: String) {
        lead = .owl; self.title = title; self.text = text
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            leadView
                .frame(width: 44, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Text(text)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var leadView: some View {
        switch lead {
        case .symbol(ProjectStatus.findsJarAsset, _):
            FindsJarIcon(size: 12)
                .foregroundStyle(.secondary)
        case let .symbol(name, tint):
            Image(systemName: name)
                .font(.system(size: 12))
                .foregroundStyle(tint ?? .secondary)
        case let .keys(keys):
            Text(keys)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
        case let .step(number):
            Text("\(number)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Color.primary.opacity(0.07)))
        case .owl:
            ReshelfOwlMark(size: 12)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - About links

private struct AboutLink: Identifiable {
    let name: String
    /// File name (no extension) in the bundled SocialIcons folder, or at the
    /// top of Resources for the extra credit link.
    let icon: String
    let url: String
    var iconInSocialIcons = true
    var id: String { icon }

    /// The mono mark, as a template image so it takes the label color.
    var image: NSImage? {
        guard let url = Bundle.main.url(forResource: icon, withExtension: "pdf",
                                        subdirectory: iconInSocialIcons ? "SocialIcons" : nil),
              let image = NSImage(contentsOf: url) else { return nil }
        image.isTemplate = true
        return image
    }
}

/// The optional extra site in About, read from `extra-credit-link.json` in
/// the app's Resources. Only a private build has that file.
enum ExtraCreditLink {
    static let fileName = "extra-credit-link"

    fileprivate static func load(from bundle: Bundle = .main) -> AboutLink? {
        guard let url = bundle.url(forResource: fileName, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let fields = try? JSONDecoder().decode([String: String].self, from: data),
              let name = fields["name"], let link = fields["url"], let icon = fields["icon"],
              link.hasPrefix("https://") else { return nil }
        return AboutLink(name: name, icon: icon, url: link, iconInSocialIcons: false)
    }
}

/// One icon-only link: the mark on a quiet rounded square, a touch brighter on
/// hover. The name is the tooltip and the accessibility label.
/// Whose work is inside the app, with the license text each asks to keep with
/// it (`extras/licenses`, copied into the bundle; `Tests/PackageLicenses`).
private struct AcknowledgementsSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Text("Acknowledgements")
                .font(.system(size: 15, weight: .semibold))
                .padding(.top, 20)
                .padding(.bottom, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(PackageLicense.all) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.name)
                                .font(.system(size: 13, weight: .semibold))
                            Text(item.what)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            if let text = item.text() {
                                Text(text)
                                    .font(.system(size: 11))
                                    .foregroundStyle(ShelfTheme.muted)
                                    .lineSpacing(2)
                                    .padding(.top, 6)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
            }
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .mainButton()
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 440, height: 460)
        .background(ShelfTheme.paper)
    }
}

private struct AboutLinkButton: View {
    let link: AboutLink
    @State private var isHovered = false

    var body: some View {
        Button {
            if let url = URL(string: link.url) { NSWorkspace.shared.open(url) }
        } label: {
            Group {
                if let image = link.image {
                    Image(nsImage: image)
                        .renderingMode(.template)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                } else {
                    Image(systemName: "link")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                }
            }
            .frame(width: 17, height: 17)
            .foregroundStyle(isHovered ? .primary : .secondary)
            .frame(width: 38, height: 38)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(isHovered ? 0.10 : 0.06))
            }
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(link.name)
        .accessibilityLabel(link.name)
    }
}

// MARK: - Reorderable section list

/// A list of sections to show or hide and drag into order: the Sidebar and
/// the Inspector lists in Settings > Layout use this one
/// component, so they look and work the same (Kika's same-feature-same-look
/// rule).
struct ReorderableSectionList: View {
    struct Item: Identifiable, Equatable {
        let id: String
        let title: String
        var icon: String = ""
        /// The GitHub mark instead of an SF Symbol (My Repos).
        var usesGitHubMark = false
        var canHide = true
    }

    let items: [Item]
    let isVisible: (String) -> Bool
    let setVisible: (String, Bool) -> Void
    /// Drop `dropped` onto `onto`.
    let move: (_ dropped: String, _ onto: String) -> Void

    var body: some View {
        VStack(spacing: 2) {
            ForEach(items) { item in
                row(item)
                    .draggable(item.id) {
                        row(item).frame(width: 280).opacity(0.8)
                    }
                    .dropDestination(for: String.self) { dropped, _ in
                        guard let id = dropped.first, id != item.id,
                              items.contains(where: { $0.id == id }) else { return false }
                        withAnimation(.easeInOut(duration: 0.25)) { move(id, item.id) }
                        return true
                    }
            }
        }
    }

    private func row(_ item: Item) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11))
                // The quiet control level of the header icons (look 3: the
                // tertiary handles were nearly invisible in light).
                .foregroundStyle(ShelfTheme.ink.opacity(HeaderIconImage.rest))
                .accessibilityLabel("Drag to reorder")
            Group {
                if item.usesGitHubMark {
                    GitHubMarkIcon(size: 12)
                } else if item.icon == GitLogomarkIcon.assetName {
                    GitLogomarkIcon(size: 12)
                } else {
                    Image(systemName: item.icon)
                        .font(.system(size: 12))
                }
            }
            .foregroundStyle(.secondary)
            .frame(width: 16)
            Text(item.title)
                .font(.system(size: 13))
            Spacer()
            Toggle(item.title, isOn: Binding(get: { isVisible(item.id) }, set: { setVisible(item.id, $0) }))
                .toggleStyle(.switch)
                // The same switch as every other Settings row (look 2).
                .controlSize(.regular)
                .labelsHidden()
                .disabled(!item.canHide)
                .help(item.canHide ? "" : "Always shown")
        }
        // Full-size switches, tighter rows: both lists still fit the page.
        .padding(.vertical, 1)
        .contentShape(Rectangle())
    }
}

// MARK: - Fits filter form

/// The Fits filter and limit, one look in both places (Kika's same-feature-
/// same-look rule): Settings > Fits (the main filter) and right-click a repo
/// under My Repos > Filter (its own).
struct FitSettingsForm: View {
    @Binding var settings: FitSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsRow("Most fits", detail: "Only real fits are listed.") {
                Picker("Most fits", selection: $settings.limit) {
                    ForEach(FitScorer.limitChoices, id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            SettingsRow("Same language only", detail: "Only shelf repos in your repo's main language on GitHub.") {
                Toggle("Same language only", isOn: $settings.filters.sameLanguage)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }
            SettingsRow("Updated", detail: "When the repo last changed on GitHub.") {
                Picker("Updated", selection: $settings.filters.updated) {
                    ForEach(FitFilters.Updated.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            SettingsRow("Hide GPL and AGPL",
                        detail: "They ask you to share your code too. \(FitFilters.noClearLicenseNote)") {
                Toggle("Hide GPL and AGPL", isOn: $settings.filters.hideStrongCopyleft)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }
            SettingsRow("Hide archived repos", detail: "Repos their owner stopped working on.") {
                Toggle("Hide archived repos", isOn: $settings.filters.hideArchived)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }
        }
    }
}

/// Right-click a repo under My Repos > Filter: the same form, filled from the
/// main filter. Any change gives the repo its own; Use Main Filter undoes it.
struct RepoFitFilterPopover: View {
    let repoID: UUID
    @Environment(\.modelContext) private var modelContext
    @Query private var repos: [MyRepo]
    @AppStorage(FitScorer.limitKey) private var fitsLimit = FitScorer.defaultLimit
    @AppStorage(FitFilters.sameLanguageKey) private var fitsSameLanguage = false
    @AppStorage(FitFilters.updatedKey) private var fitsUpdated = FitFilters.Updated.any.rawValue
    @AppStorage(FitFilters.hideStrongCopyleftKey) private var fitsHideCopyleft = false
    @AppStorage(FitFilters.hideArchivedKey) private var fitsHideArchived = false

    private var main: FitSettings {
        FitSettings(filters: FitFilters(sameLanguage: fitsSameLanguage,
                                        updated: FitFilters.Updated(rawValue: fitsUpdated) ?? .any,
                                        hideStrongCopyleft: fitsHideCopyleft, hideArchived: fitsHideArchived),
                    limit: FitScorer.limitChoices.contains(fitsLimit) ? fitsLimit : FitScorer.defaultLimit)
    }

    var body: some View {
        let repo = repos.first { $0.id == repoID }
        let own = repo.flatMap { FitSettings.decode($0.fitSettingsJSON) }
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Filter for \(repo?.displayName ?? "this repo")")
                    .font(.system(size: 13, weight: .semibold))
                Text(own == nil ? "Uses the main filter. A change gives it its own." : "Has its own filter.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            FitSettingsForm(settings: Binding(
                get: { own ?? main },
                set: { ProjectFitsService.setOwnSettings($0, for: repoID, in: modelContext) }))
            HStack {
                Spacer()
                Button("Use Main Filter") {
                    ProjectFitsService.setOwnSettings(nil, for: repoID, in: modelContext)
                }
                .disabled(own == nil)
            }
        }
        .padding(18)
        .frame(width: 460)
    }
}

/// What is what: shelves, row icons, fits, keys and the agent skill. Its own
/// window from Help > reshelf Guide; as a Settings tab it was twice the page
/// (Design Ops, Settings: no tab scrolls on and on).
struct GuideView: View {
    static let windowID = "guide"

    var body: some View {
        guide
            .background(ShelfTheme.paper.ignoresSafeArea())
    }

    private var guide: some View {
        SettingsPage {
            SettingsSection("Shelves") {
                GuideRow(symbol: ProjectStatus.topShelf.iconName, tint: SidebarItem.topShelf.sidebarTint,
                         title: "Top Shelf", text: "Your keepers. Your agent looks here first.")
                GuideRow(symbol: ProjectStatus.collector.iconName, tint: nil,
                         title: "The Collector", text: "Where every new repo lands.")
                GuideRow(symbol: ProjectStatus.yardSale.iconName, tint: SidebarItem.yardSale.sidebarTint,
                         title: "Yard Sale", text: "On the way out. Agents skip it.")
            }
            SettingsDivider()
            SettingsSection("Icons in the list") {
                GuideRow(symbol: SidebarItem.clonedSymbol, tint: nil,
                         title: "Cloned", text: "On disk. An orange dot means updates to pull.")
                GuideRow(symbol: "exclamationmark.triangle", tint: nil,
                         title: "No clear license", text: LicenseGroup.noClearLicense.rule)
                GuideRow(symbol: ReshelfMarks.uiSymbol, tint: nil,
                         title: "You like its look", text: "Marked for its UI. Agents study these first for design work.")
                GuideRow(symbol: ReshelfMarks.noteSymbol, tint: nil,
                         title: "Your note", text: "You wrote why you saved it. Hold the pointer on it to read.")
                GuideRow(owlTitle: "Reshelfed", text: "Its code or its idea went into one of your projects, with a thank-you line.")
            }
            SettingsDivider()
            SettingsSection("Licenses", detail: "Cloning to read is fine for every repo. What its license allows is copying its code.") {
                GuideRow(symbol: "checkmark.circle", tint: nil,
                         title: "Permissive (MIT, BSD, Apache)", text: LicenseGroup.permissive.rule)
                GuideRow(symbol: "arrow.triangle.2.circlepath", tint: nil,
                         title: "Share-alike (GPL, AGPL, LGPL, MPL)", text: LicenseGroup.shareAlike.rule)
                GuideRow(symbol: "hand.raised", tint: nil,
                         title: "Limited use (BUSL, SSPL, non-commercial)", text: LicenseGroup.limitedUse.rule)
                GuideRow(symbol: "exclamationmark.triangle", tint: nil,
                         title: "No clear license", text: "Read only. Don't copy its code. A license reshelf does not know: read its LICENSE file first.")
            }
            SettingsDivider()
            SettingsSection("My Repos and Fits") {
                GuideRow(step: 1, title: "Add your repos",
                         text: "The + next to My Repos lists your own GitHub repos. Pick the ones you work on.")
                GuideRow(step: 2, title: "Find Fits",
                         text: "Reads its README and lists the shelf repos that fit it, best first, with a line on why. It runs only when you ask.")
                GuideRow(step: 3, title: "New Fits",
                         text: "Looks only at repos saved or changed since the last run. Analyze All Fits looks at your whole shelf.")
                GuideRow(symbol: "circle.fill", tint: ShelfTheme.accent.opacity(0.7),
                         title: "New fit", text: "Not in the list the run before.")
                GuideRow(symbol: "eye.slash", tint: nil, title: "Hide a fit",
                         text: "Right-click it. It stays hidden through later runs until Show Hidden Fits.")
                GuideRow(symbol: "line.3.horizontal.decrease.circle", tint: nil, title: "Fits settings",
                         text: "How many fits, and filters: language, last update, licenses, archived.")
            }
            SettingsDivider()
            SettingsSection("Keys") {
                GuideRow(keys: "⌘N", title: "Quick Capture", text: "Save a repo from its GitHub link.")
                GuideRow(keys: "⌘V", title: "Paste a link", text: "A copied GitHub link opens Quick Capture.")
                GuideRow(keys: "⌘K", title: "Search", text: "Find anything on your shelf.")
                GuideRow(keys: "⌘T ⌘Y", title: "Move", text: "To Top Shelf or Yard Sale. ⌘⇧G: The Collector.")
                GuideRow(keys: "⌘U", title: "Pull clones", text: "Pull the clones with updates. ⌘⇧U checks them all first.")
                GuideRow(keys: "⌘S ⌘I", title: "Panels", text: "Show or hide the sidebar and the inspector.")
            }
            SettingsDivider()
            SettingsSection("With your agent") {
                GuideRow(step: 1, title: "Install the skill", text: "Settings, Library, Agent Skill: Install for Claude Code, or Save Copy for another agent.")
                GuideRow(step: 2, title: "Ask about your shelf", text: "“Look at my shelf for a markdown editor.”")
                GuideRow(step: 3, title: "It finds and clones",
                         text: "Top Shelf first, then The Collector. It warns about licenses and clones only after you say yes.")
                GuideRow(step: 4, title: "Inside one of your repos",
                         text: "It reads that repo's saved fits first. It never runs Find Fits itself.")
                GuideRow(step: 5, title: "When it uses code",
                         text: "It marks the repo Reshelfed and offers a GitHub star. It stars only after your yes.")
            }
        }
    }
}
