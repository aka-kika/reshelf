import SwiftUI
import SwiftData

struct QuickCaptureSheet: View {
    @Binding var isPresented: Bool
    var onSave: (ToolProject) -> Void
    var initialURL: String = ""
    /// Called when the pasted repo is already on the shelf and the user asks to
    /// see it (Return / "Show in List") — the owner selects it in the list.
    var onOpenExisting: ((ToolProject) -> Void)? = nil

    @Environment(\.modelContext) private var modelContext
    @AppStorage(CaptureAssist.storageKey) private var captureAssistEnabled = true
    @AppStorage(CaptureAssist.autoGenerateKey) private var captureAutoGenerate = true
    @Query private var existingProjects: [ToolProject]
    @State private var shelfKeys = CatalogMemo<CatalogStamp, [String: ToolProject]>()

    @State private var urlText: String = ""
    @State private var isFetching: Bool = false
    @State private var errorMessage: String?
    @State private var fetchedInfo: GitHubRepoInfo?
    /// The URL `fetchedInfo` belongs to — editing the field to a different URL
    /// invalidates the fetch, otherwise Enter/Save would file repo A's metadata
    /// under repo B's address.
    @State private var fetchedURL: String = ""
    @State private var isGeneratingAI: Bool = false
    @State private var aiSuggestion: String = ""
    @State private var hasGeneratedAISuggestion: Bool = false
    /// Last values the on-device model wrote, so Re-generate can safely
    /// overwrite its own fills without touching user edits.
    @State private var lastAIUseCases: String = ""
    @State private var lastAINote: String = ""

    // Editable fields after fetch
    @State private var name: String = ""
    @State private var shortDescription: String = ""
    @State private var longDescription: String = ""
    @State private var websiteURL: String = ""
    @State private var category: String = ""
    @State private var status: ProjectStatus = .collector
    @State private var tagsText: String = ""
    @State private var useCasesText: String = ""
    @State private var notes: String = ""
    /// Human-only; Capture Assist never fills this.
    @State private var personalNote: String = ""
    @State private var stars: String = ""
    @State private var license: String = ""
    /// GitHub's `pushed_at` for the fetched repo — carried into the saved
    /// project so the list can sort by upstream activity.
    @State private var lastUpdatedDate: Date?
    @State private var isLocalFirst: Bool = false
    @State private var isSelfHosted: Bool = false
    /// The rarely-touched fields live behind this disclosure — capture is
    /// paste → Enter → Enter, so the default view is just the card + two decisions.
    @State private var showsMoreDetails: Bool = false
    /// Measured height of the scrollable body, so the sheet hugs its content
    /// instead of guessing fixed heights (which left a blank band or clipped).
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            linkBar
            if duplicateProject != nil || fetchedInfo != nil {
                ColumnHairline(inset: Self.side)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let dup = duplicateProject {
                        existingCard(dup)
                            .padding(.vertical, 16)
                    } else if let info = fetchedInfo {
                        repoCard(info)
                            .padding(.top, 18)
                            .padding(.bottom, 16)

                        // The decisions worth making at capture time.
                        VStack(alignment: .leading, spacing: 8) {
                            row("Shelf") {
                                Picker("", selection: $status) {
                                    ForEach(ProjectStatus.allCases, id: \.self) { s in
                                        Text(s.displayName).tag(s)
                                    }
                                }
                                .pickerStyle(.menu).labelsHidden().fixedSize()
                            }
                            row("Category") {
                                CategoryMenuPicker(selection: $category)
                            }
                            row("Why") {
                                CaptureTextField(prompt: "Why you're saving this", text: $personalNote)
                            }
                            // Capture Assist writes this. It used to be saved with
                            // no field on the form, so the note arrived unseen.
                            row("Notes") {
                                CaptureTextField(prompt: "Optional", text: $notes)
                            }
                            if showsMoreDetails {
                                detailFields
                            }
                        }
                        .padding(.bottom, 16)
                    }
                }
                .padding(.horizontal, Self.side)
                .background(GeometryReader { geo in
                    Color.clear.preference(key: CaptureContentHeightKey.self, value: geo.size.height)
                })
            }
            .quietScrollBars()
            // Grows with the content up to a cap, then scrolls (More details).
            .frame(height: min(contentHeight, 560))
            .onPreferenceChange(CaptureContentHeightKey.self) { contentHeight = $0 }

            if duplicateProject != nil || fetchedInfo != nil {
                ColumnHairline(inset: Self.side)
                footer
            }
        }
        .frame(width: 520)
        .background(ShelfTheme.paper)
        .animation(.easeInOut(duration: 0.2), value: contentHeight)
        .onAppear {
            if !initialURL.isEmpty {
                urlText = initialURL
                // Already shelved: nothing to fetch — the card says so and
                // Return jumps to it.
                if duplicateProject == nil { fetchRepo() }
            }
        }
    }

    /// Design Ops space.panel: the sheet's content keeps 20 from each side.
    private static let side: CGFloat = 20
    /// The left column the row names sit in.
    private static let labelWidth: CGFloat = 72

    /// One large field, the way a capture panel opens: paste, Return fetches,
    /// Return again saves. No title row and no Fetch button: Return does it.
    private var linkBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "link")
                    .font(.system(size: 14, weight: .light))
                    .foregroundStyle(ShelfTheme.muted)
                TextField("Paste a GitHub repo link", text: $urlText)
                    .tint(ShelfTheme.textBoxTint)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16))
                    .foregroundStyle(ShelfTheme.text)
                    .onSubmit { handleSubmit() }
                    .onChange(of: urlText) {
                        // An old fetch error would hide the link hint.
                        if fetchedInfo == nil { errorMessage = nil }
                        guard fetchedInfo != nil,
                              urlText.trimmingCharacters(in: .whitespaces) != fetchedURL else { return }
                        fetchedInfo = nil
                        errorMessage = nil
                    }
                if isFetching {
                    ProgressView().controlSize(.small)
                } else if fetchedInfo == nil, duplicateProject == nil, isRepoLink {
                    Text("Return to fetch")
                        .font(.system(size: 11))
                        .foregroundStyle(ShelfTheme.muted)
                }
                // Until the footer shows, Cancel sits here (Escape works too).
                if fetchedInfo == nil, duplicateProject == nil {
                    Button("Cancel") { isPresented = false }
                        .buttonStyle(.plain)
                        .font(.system(size: 12.5))
                        .foregroundStyle(ShelfTheme.muted)
                        .keyboardShortcut(.cancelAction)
                }
            }
            if let error = errorMessage {
                Text(error)
                    .font(.system(size: 11)).foregroundStyle(.red)
                    .padding(.leading, 24)
            } else if !isRepoLink, !urlText.trimmingCharacters(in: .whitespaces).isEmpty {
                Text("Not a GitHub repo link yet. Use one like github.com/owner/repo.")
                    .font(.system(size: 11)).foregroundStyle(ShelfTheme.muted)
                    .padding(.leading, 24)
            }
        }
        .padding(.horizontal, Self.side)
        .padding(.vertical, 16)
    }

    /// More details on the left, the sheet's two buttons on the right, as a
    /// Mac sheet ends. Return and Escape keep their jobs.
    private var footer: some View {
        HStack(spacing: 10) {
            if fetchedInfo != nil {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { showsMoreDetails.toggle() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.forward")
                            .font(.system(size: 9, weight: .semibold))
                            .rotationEffect(.degrees(showsMoreDetails ? 90 : 0))
                        Text(showsMoreDetails ? "Fewer details" : "More details")
                            .font(.system(size: 12.5))
                    }
                    .foregroundStyle(ShelfTheme.muted)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
            Button("Cancel") { isPresented = false }
                .keyboardShortcut(.cancelAction)
            if duplicateProject != nil {
                Button("Show in List") { openExisting() }
                    .mainButton()
                    .keyboardShortcut(.defaultAction)
            } else {
                Button("Save") { saveProject() }
                    .mainButton()
                    .disabled(name.isEmpty || !isRepoLink)
                    // Return saves once a repo is fetched, so ⌘K → paste →
                    // Enter (fetch) → Enter (save) needs no mouse.
                    .keyboardShortcut(.defaultAction)
            }
        }
        .controlSize(.regular)
        .padding(.horizontal, Self.side)
        .padding(.vertical, 12)
    }

    /// Shown instead of a fetch when the URL is already on the shelf.
    private func existingCard(_ project: ToolProject) -> some View {
        HStack(spacing: 12) {
            ProjectIcon(project: project, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text("Already on your shelf")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(ShelfTheme.ink)
                Text([project.name, project.status.displayName, project.category]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · "))
                    .font(.system(size: 11))
                    .foregroundStyle(ShelfTheme.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private func openExisting() {
        guard let dup = duplicateProject else { return }
        onOpenExisting?(dup)
        isPresented = false
    }

    /// The repo the way the shelf will remember it: identity and facts on
    /// the paper itself, no box around them.
    private func repoCard(_ info: GitHubRepoInfo) -> some View {
        HStack(alignment: .top, spacing: 12) {
            AsyncImage(url: ownerAvatarURL) { image in
                image.resizable().interpolation(.high)
            } placeholder: {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(ShelfTheme.ink.opacity(0.06))
                    .overlay {
                        Image(systemName: "shippingbox")
                            .font(.system(size: 16, weight: .light))
                            .foregroundStyle(ShelfTheme.muted)
                    }
            }
            .frame(width: 40, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(name.isEmpty ? "Repo" : name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(ShelfTheme.ink)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    if let owner = repoOwner { Text(owner); dot }
                    if !stars.isEmpty {
                        Image(systemName: "star.fill")
                            .font(.system(size: 9))
                            // Gray, as in the inspector (color pass, 20 Dec).
                            .foregroundStyle(.secondary)
                        Text(stars)
                        dot
                    }
                    Text(displayLicense)
                    LicenseInfoButton(license: license)
                    if let language = info.language, !language.isEmpty {
                        dot
                        Text(language)
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(ShelfTheme.muted)
                .lineLimit(1)

                if !shortDescription.isEmpty {
                    Text(shortDescription)
                        .font(.system(size: 12.5))
                        .foregroundStyle(ShelfTheme.text)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                }

                if let site = WebLink.url(websiteURL) {
                    Link(destination: site) {
                        Text(websiteURL
                            .replacingOccurrences(of: "https://", with: "")
                            .replacingOccurrences(of: "http://", with: ""))
                            .lineLimit(1)
                            .font(.system(size: 11))
                            .foregroundStyle(ShelfTheme.link)
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var dot: some View {
        Text("·").foregroundStyle(ShelfTheme.muted)
    }

    /// "owner" from the fetched full name (or the pasted URL as a fallback).
    private var repoOwner: String? {
        if let full = fetchedInfo?.fullName, full.contains("/") {
            return full.components(separatedBy: "/").first
        }
        let parts = urlText
            .replacingOccurrences(of: "https://github.com/", with: "")
            .split(separator: "/")
        return parts.first.map(String.init)
    }

    private var ownerAvatarURL: URL? {
        repoOwner.flatMap { URL(string: "https://github.com/\($0).png?size=64") }
    }

    /// The card shows a human license, never raw SPDX noise.
    private var displayLicense: String {
        let cleaned = license.trimmingCharacters(in: .whitespaces)
        if cleaned.isEmpty || cleaned.uppercased() == "NOASSERTION" { return "No license" }
        return cleaned
    }

    /// Rarely-touched fields, opened from the footer. Capture stays two Enters.
    private var detailFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            ColumnHairline()
                .padding(.vertical, 8)
            // AI suggestions stay zero-setup: they appear only when Capture
            // Assist is on and on-device Apple Intelligence is available.
            // No keys, no config, no provider to choose.
            if captureAssistEnabled && AppleIntelligenceService.availability.isAvailable {
                aiSuggestionsSection
                    .padding(.bottom, 6)
            }
            row("Name") { CaptureTextField(prompt: "", text: $name) }
            // Only the website here: a second GitHub link field edited the
            // top one, and one typed letter cleared the fetched repo and
            // folded this form away (review 18 Dec, P0).
            row("Website") { CaptureTextField(prompt: "Optional", text: $websiteURL) }
            row("Summary") { CaptureTextField(prompt: "One line", text: $shortDescription) }
            row("About", top: true) {
                CaptureTextEditor(prompt: "Longer description", text: $longDescription)
            }
            row("Use cases", top: true) {
                CaptureTextEditor(prompt: "One per line", text: $useCasesText)
            }
            row("Tags") { CaptureTextField(prompt: "Comma-separated", text: $tagsText) }
            row("Flags") {
                HStack(spacing: 16) {
                    Toggle("Self-Hosted", isOn: $isSelfHosted)
                    Toggle("Local-First", isOn: $isLocalFirst)
                }
                .toggleStyle(.checkbox)
                .font(.system(size: 12.5))
            }
        }
    }

    /// A form row: its name in a narrow left column, the control beside it.
    private func row<Content: View>(_ title: String, top: Bool = false,
                                    @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: top ? .top : .center, spacing: 12) {
            Text(title)
                .font(.system(size: 12.5))
                .foregroundStyle(ShelfTheme.muted)
                .frame(width: Self.labelWidth, alignment: .leading)
                .padding(.top, top ? 6 : 0)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 28)
    }

    private var aiSuggestionsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                // Never the sparkle icon (Kika's rule for every app).
                Image(systemName: "lightbulb")
                    .font(.system(size: 12, weight: .light))
                    .foregroundStyle(ShelfTheme.muted)
                Text(hasGeneratedAISuggestion ? "Filled on this Mac" : "Fill use cases, a note and tags")
                    .font(.system(size: 12.5))
                    .foregroundStyle(ShelfTheme.text)
                Spacer()
                if isGeneratingAI {
                    ProgressView().controlSize(.small)
                } else {
                    Button(hasGeneratedAISuggestion ? "Fill Again" : "Fill with Apple Intelligence") {
                        generateAI()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(aiAvailable ? ShelfTheme.link : ShelfTheme.muted)
                    .disabled(!aiAvailable)
                }
            }

            if let unavailable = aiUnavailableReason {
                Label(unavailable, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 11))
                    .foregroundStyle(ShelfTheme.muted)
            } else if !hasGeneratedAISuggestion {
                Text("On-device. Nothing leaves this Mac.")
                    .font(.system(size: 11))
                    .foregroundStyle(ShelfTheme.muted)
                    .padding(.leading, 20)
            }

            if !aiSuggestion.isEmpty {
                Text(aiSuggestion)
                    .font(.system(size: 11))
                    .foregroundStyle(ShelfTheme.muted)
                    .lineSpacing(2)
                    .padding(.leading, 20)
            }
        }
    }

    // MARK: - Fetch GitHub Data

    /// Return-key handler: fetch when nothing is fetched yet, otherwise save.
    /// Keeps the whole capture keyboard-only (paste → Enter → Enter).
    private func handleSubmit() {
        // Return while the fetch is in flight used to start a second request.
        if isFetching { return }
        if duplicateProject != nil {
            openExisting()
        } else if fetchedInfo == nil {
            fetchRepo()
        } else if !name.isEmpty, isRepoLink {
            saveProject()
        }
    }

    /// Save and Fetch need a link GitHub can answer for: any other text would
    /// be saved as the repo's GitHub URL (reshelf captures GitHub repos only).
    private var isRepoLink: Bool {
        GitHubRepositoryURL.ownerAndRepo(from: urlText) != nil
    }

    private func fetchRepo() {
        let trimmed = urlText.trimmingCharacters(in: .whitespaces)
        guard !isFetching, !trimmed.isEmpty, duplicateProject == nil else { return }
        isFetching = true; errorMessage = nil
        // A form already filled from another repo: what it holds now is that
        // repo's. The first fetch keeps whatever was typed before it.
        let leftovers = fetchedURL.isEmpty ? nil : currentCarryFields

        Task {
            do {
                let info = try await QuickCaptureService.fetchRepoInfo(githubURL: trimmed)
                await MainActor.run {
                    isFetching = false
                    // The link was edited while this fetch ran: its result
                    // belongs to the old link, so it must not enable Save.
                    guard urlText.trimmingCharacters(in: .whitespaces) == trimmed else { return }
                    fetchedInfo = info
                    fetchedURL = trimmed
                    populateFields(from: info, url: trimmed, leftovers: leftovers)
                }
            } catch {
                await MainActor.run {
                    isFetching = false
                    guard urlText.trimmingCharacters(in: .whitespaces) == trimmed else { return }
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private var currentCarryFields: CaptureLeftovers {
        CaptureLeftovers(useCases: useCasesText, notes: notes, personalNote: personalNote,
                         isSelfHosted: isSelfHosted, isLocalFirst: isLocalFirst)
    }

    private func populateFields(from info: GitHubRepoInfo, url: String, leftovers: CaptureLeftovers?) {
        aiSuggestion = ""
        hasGeneratedAISuggestion = false
        lastAIUseCases = ""
        lastAINote = ""
        name = info.fullName?.components(separatedBy: "/").last ?? name
        shortDescription = info.cleanDescription ?? ""
        longDescription = info.cleanDescription ?? ""
        websiteURL = info.homepage ?? ""
        stars = info.stars.map(GitHubRepoInfo.formattedStars) ?? ""
        license = info.licenseText
        lastUpdatedDate = info.pushedAt.flatMap(GitHubDate.parse)
        tagsText = info.topics?.joined(separator: ", ") ?? ""
        // A second link must not keep the first repo's note, use cases, "why"
        // or flags. Anything typed while this fetch ran stays.
        if let leftovers {
            let kept = leftovers.cleared(from: currentCarryFields)
            useCasesText = kept.useCases
            notes = kept.notes
            personalNote = kept.personalNote
            isSelfHosted = kept.isSelfHosted
            isLocalFirst = kept.isLocalFirst
        }

        // Auto-classify category from language, topics, and description
        category = CategoryClassifier.classify(
            language: info.language,
            topics: info.topics,
            description: info.cleanDescription,
            name: info.fullName?.components(separatedBy: "/").last
        )

        if let topics = info.topics {
            if topics.contains("self-hosted") { isSelfHosted = true }
            if topics.contains("local-first") { isLocalFirst = true }
        }
        // New captures land in The Collector by default — you decide what gets
        // promoted to Top Shelf or sent to the Yard Sale.
    }

    // MARK: - AI Generation

    /// Whether "Generate with AI" can run: reshelf generates on-device only.
    private var aiAvailable: Bool { aiUnavailableReason == nil }

    /// User-facing reason the AI step is disabled, or `nil` when it's ready.
    private var aiUnavailableReason: String? {
        let status = AppleIntelligenceService.availability
        return status.isAvailable ? nil : status.label
    }

    private func generateAI() {
        guard !name.isEmpty, aiAvailable else { return }
        isGeneratingAI = true
        generateWithAppleIntelligence()
    }

    /// On-device path: guided generation fills the capture fields directly —
    /// use cases, note, tags, and quick flags — instead of a text blob.
    private func generateWithAppleIntelligence() {
        let prompt = """
        Project: \(name)
        Description: \(shortDescription)
        Long description: \(longDescription)
        Category: \(category)
        GitHub stars: \(stars)
        License: \(license)
        Existing tags: \(tagsText)
        """
        Task {
            do {
                let suggestion = try await AppleIntelligenceService.suggestCapture(prompt: prompt)
                await MainActor.run {
                    applyCaptureSuggestion(suggestion)
                    isGeneratingAI = false
                }
            } catch {
                await MainActor.run {
                    aiSuggestion = "⚠️ Apple Intelligence: \(error.localizedDescription)"
                    isGeneratingAI = false
                }
            }
        }
    }

    /// Fills empty fields (or re-fills ones still holding the previous AI values,
    /// so Re-generate works) without clobbering anything the user typed.
    private func applyCaptureSuggestion(_ suggestion: AppleIntelligenceService.CaptureSuggestion) {
        let currentUseCases = useCasesText.trimmingCharacters(in: .whitespacesAndNewlines)
        if currentUseCases.isEmpty || currentUseCases == lastAIUseCases {
            useCasesText = suggestion.useCases.joined(separator: "\n")
            lastAIUseCases = useCasesText
        }
        let currentNotes = notes.trimmingCharacters(in: .whitespaces)
        if currentNotes.isEmpty || currentNotes == lastAINote {
            notes = suggestion.note.trimmingCharacters(in: .whitespaces)
            lastAINote = notes
        }
        let existingTags = Set(tagsText.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        let newTags = suggestion.tags
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !existingTags.contains($0.lowercased()) }
        if !newTags.isEmpty {
            let base = tagsText.trimmingCharacters(in: .whitespaces)
            tagsText = base.isEmpty ? newTags.joined(separator: ", ")
                                    : base + ", " + newTags.joined(separator: ", ")
        }
        if suggestion.isLocalFirst { isLocalFirst = true }
        if suggestion.isSelfHosted { isSelfHosted = true }
        hasGeneratedAISuggestion = true
        aiSuggestion = "Filled use cases, note, and tags on-device. Edit anything before saving."
    }

    /// An existing catalog entry for the same repo being captured, if any — used to
    /// block duplicate saves and warn the user.
    private var duplicateProject: ToolProject? {
        let key = GitHubRepositoryURL.dedupKey(for: urlText)
        guard !key.isEmpty else { return nil }
        // The shelf's keys, worked out once per change (review 21 Dec: every
        // key press parsed every repo's link, several times per redraw).
        let stamp = CatalogStamp(saves: CatalogSave.revision, rows: existingProjects.count, refresh: 0)
        let byKey = shelfKeys.value(for: stamp) {
            Dictionary(existingProjects.map { (GitHubRepositoryURL.cachedDedupKey(for: $0.githubURL), $0) },
                       uniquingKeysWith: { first, _ in first })
        }
        return byKey[key]
    }

    private func saveProject() {
        // Safety net behind the disabled Save button / Enter handler.
        guard duplicateProject == nil, isRepoLink else { return }
        let project = ToolProject(
            name: name.trimmingCharacters(in: .whitespaces),
            shortDescription: shortDescription.trimmingCharacters(in: .whitespaces),
            longDescription: longDescription,
            githubURL: WebLink.normalized(urlText),
            websiteURL: WebLink.normalized(websiteURL),
            category: category.trimmingCharacters(in: .whitespaces),
            status: status,
            license: license.trimmingCharacters(in: .whitespaces),
            stars: stars.trimmingCharacters(in: .whitespaces),
            tags: tagsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty },
            useCases: useCasesText.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty },
            notes: notes.trimmingCharacters(in: .whitespaces),
            personalNote: personalNote.trimmingCharacters(in: .whitespacesAndNewlines),
            lastUpdatedDate: lastUpdatedDate,
            isLocalFirst: isLocalFirst,
            isSelfHosted: isSelfHosted
        )
        modelContext.insert(project)
        guard CatalogSave.save(modelContext, "\(project.name)") else {
            // Take the unsaved insert back out, so Save again can't add it twice.
            modelContext.delete(project)
            return
        }
        // Reuse the fetched info only if the link wasn't changed after fetching.
        let prefetched = GitHubRepositoryURL.dedupKey(for: fetchedURL) == GitHubRepositoryURL.dedupKey(for: urlText)
            ? fetchedInfo : nil
        CatalogCaptureIntelligenceService.upsertFromCatalogSave(project, prefetched: prefetched)
        IconFetcher.fetch(for: project, in: modelContext)
        // Hands-free capture assist: fill use cases/note/tags in the background
        // after the sheet closes, so saving stays instant.
        if captureAssistEnabled, captureAutoGenerate, project.useCases.isEmpty {
            let context = modelContext
            Task { await CaptureAssistService.fillIfNeeded(project, context: context) }
        }
        onSave(project)
        isPresented = false
    }
}

private struct CaptureContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// A plain field on a soft fill (Design Ops: ink at 0.06 over the paper,
/// radius.row 6, height.row 28), with a hairline of the accent while typing.
private struct CaptureTextField: View {
    let prompt: String
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        TextField(prompt, text: $text)
            .tint(ShelfTheme.textBoxTint)
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .foregroundStyle(ShelfTheme.text)
            .focused($focused)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(CaptureFieldBackground(focused: focused))
    }
}

/// The same look for a few lines of text.
private struct CaptureTextEditor: View {
    let prompt: String
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        TextEditor(text: $text)
            .tint(ShelfTheme.textBoxTint)
            .font(.system(size: 12.5))
            .foregroundStyle(ShelfTheme.text)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.never)
            .focused($focused)
            .frame(height: 56)
            .padding(.horizontal, 4)
            .padding(.vertical, 5)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(prompt)
                        .font(.system(size: 12.5))
                        .foregroundStyle(ShelfTheme.muted.opacity(0.7))
                        .padding(.leading, 9)
                        .padding(.top, 5)
                        .allowsHitTesting(false)
                }
            }
            .background(CaptureFieldBackground(focused: focused))
    }
}

private struct CaptureFieldBackground: View {
    let focused: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(ShelfTheme.ink.opacity(0.06))
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(ShelfTheme.accent.opacity(focused ? 1 : 0), lineWidth: 1)
            }
    }
}
