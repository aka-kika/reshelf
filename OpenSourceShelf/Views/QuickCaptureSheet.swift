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
            // Header
            HStack {
                Text("Quick Capture")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Button("Cancel") { isPresented = false }
                    .buttonStyle(.borderless).font(.system(size: 13))
                if duplicateProject != nil {
                    Button("Show in List") { openExisting() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small).font(.system(size: 13))
                        .keyboardShortcut(.defaultAction)
                } else if fetchedInfo != nil {
                    Button("Save") { saveProject() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small).font(.system(size: 13))
                        .disabled(name.isEmpty || duplicateProject != nil || !isRepoLink)
                        // Return saves once a repo is fetched, so ⌘K → paste →
                        // Enter (fetch) → Enter (save) needs no mouse.
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 16)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // URL input
                    VStack(alignment: .leading, spacing: 6) {
                        Text("GITHUB URL")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            TextField("https://github.com/owner/repo", text: $urlText)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 13))
                                .onSubmit { handleSubmit() }
                                .onChange(of: urlText) {
                                    // An old fetch error would hide the link hint.
                                    if fetchedInfo == nil { errorMessage = nil }
                                    guard fetchedInfo != nil,
                                          urlText.trimmingCharacters(in: .whitespaces) != fetchedURL else { return }
                                    fetchedInfo = nil
                                    errorMessage = nil
                                }
                            Button(action: fetchRepo) {
                                if isFetching {
                                    ProgressView().scaleEffect(0.6).frame(width: 16, height: 16)
                                } else {
                                    Text("Fetch")
                                        .font(.system(size: 12, weight: .medium))
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(!isRepoLink || isFetching || duplicateProject != nil)
                        }
                        if let error = errorMessage {
                            Text(error)
                                .font(.system(size: 11)).foregroundStyle(.red)
                        } else if !isRepoLink, !urlText.trimmingCharacters(in: .whitespaces).isEmpty {
                            Text("Not a GitHub repo link yet. Use one like github.com/owner/repo.")
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }

                    if let dup = duplicateProject {
                        existingCard(dup)
                    }

                    if let info = fetchedInfo {
                        repoCard(info)

                        // The decisions worth making at capture time.
                        HStack(alignment: .top, spacing: 16) {
                            field("Shelf") {
                                Picker("", selection: $status) {
                                    ForEach(ProjectStatus.allCases, id: \.self) { s in
                                        Text(s.displayName).tag(s)
                                    }
                                }
                                .pickerStyle(.menu).labelsHidden().fixedSize()
                            }
                            field("Category") {
                                CategoryMenuPicker(selection: $category)
                            }
                            Spacer(minLength: 0)
                        }

                        field("Why") {
                            TextField("Why you're saving this (optional)", text: $personalNote)
                        }

                        // Capture Assist writes this. It used to be saved with
                        // no field on the form, so the note arrived unseen.
                        field("Notes") {
                            TextField("Notes", text: $notes)
                        }

                        moreDetailsDisclosure
                    }
                }
                .padding(20)
                .background(GeometryReader { geo in
                    Color.clear.preference(key: CaptureContentHeightKey.self, value: geo.size.height)
                })
            }
            // Grows with the content up to a cap, then scrolls (More details).
            .frame(height: min(contentHeight, 640))
            .onPreferenceChange(CaptureContentHeightKey.self) { contentHeight = $0 }
        }
        .frame(width: 520)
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

    /// Shown instead of a fetch when the URL is already on the shelf.
    private func existingCard(_ project: ToolProject) -> some View {
        HStack(spacing: 12) {
            ProjectIcon(project: project, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text("Already on your shelf")
                    .font(.system(size: 13, weight: .semibold))
                Text([project.name, project.status.displayName, project.category]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · "))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Text("Return to show it")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(ShelfTheme.accent.opacity(0.08)))
    }

    private func openExisting() {
        guard let dup = duplicateProject else { return }
        onOpenExisting?(dup)
        isPresented = false
    }

    /// The repo the way the shelf will remember it: identity + facts, not fields.
    private func repoCard(_ info: GitHubRepoInfo) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                AsyncImage(url: ownerAvatarURL) { image in
                    image.resizable().interpolation(.high)
                } placeholder: {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(Color.primary.opacity(0.06))
                        .overlay {
                            Image(systemName: "shippingbox")
                                .font(.system(size: 16))
                                .foregroundStyle(.tertiary)
                        }
                }
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 9))

                VStack(alignment: .leading, spacing: 2) {
                    Text(name.isEmpty ? "Repo" : name)
                        .font(.system(size: 17, weight: .semibold))
                        .lineLimit(1)
                    if let owner = repoOwner {
                        Text(owner)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 14) {
                if !stars.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.yellow)
                        Text(stars)
                    }
                }
                HStack(spacing: 4) {
                    Text(displayLicense)
                    LicenseInfoButton(license: license)
                }
                if let language = info.language, !language.isEmpty {
                    Text(language)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.06)))
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)

            if !shortDescription.isEmpty {
                Text(shortDescription)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let site = WebLink.url(websiteURL) {
                Link(destination: site) {
                    HStack(spacing: 4) {
                        Image(systemName: "link").font(.system(size: 9))
                        Text(websiteURL
                            .replacingOccurrences(of: "https://", with: "")
                            .replacingOccurrences(of: "http://", with: ""))
                            .lineLimit(1)
                    }
                    .font(.system(size: 11))
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.035)))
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

    /// Rarely-touched fields, collapsed by default — capture stays two Enters.
    /// A plain button + chevron instead of DisclosureGroup: on macOS the group
    /// only toggles from its tiny chevron, and the whole row should be tappable.
    private var moreDetailsDisclosure: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { showsMoreDetails.toggle() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(showsMoreDetails ? 90 : 0))
                    Text("More details")
                        .font(.system(size: 12, weight: .medium))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showsMoreDetails {
                detailFields
            }
        }
    }

    private var detailFields: some View {
            VStack(alignment: .leading, spacing: 14) {
                // AI suggestions stay zero-setup: they appear only when Capture
                // Assist is on and on-device Apple Intelligence is available.
                // No keys, no config, no provider to choose.
                if captureAssistEnabled && AppleIntelligenceService.availability.isAvailable {
                    aiSuggestionsSection
                }
                field("Name") { TextField("", text: $name) }
                field("Links") {
                    TextField("GitHub URL", text: $urlText)
                    TextField("Website URL", text: $websiteURL)
                }
                field("Description") {
                    TextField("Short description", text: $shortDescription)
                    TextEditor(text: $longDescription).frame(height: 60)
                        .overlay(alignment: .topLeading) {
                            if longDescription.isEmpty {
                                Text("Long description…").font(.system(size: 12))
                                    .foregroundStyle(.tertiary).padding(.top, 8).padding(.leading, 4)
                                    .allowsHitTesting(false)
                            }
                        }
                }
                field("Use Cases") {
                    Text("One per line.")
                        .font(.system(size: 11)).foregroundStyle(.tertiary)
                    TextEditor(text: $useCasesText).frame(height: 60)
                }
                field("Tags") {
                    TextField("Comma-separated", text: $tagsText)
                }
                field("Quick Flags") {
                    Toggle("Self-Hosted", isOn: $isSelfHosted)
                    Toggle("Local-First", isOn: $isLocalFirst)
                }
            }
            .padding(.top, 10)
    }

    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary).textCase(.uppercase)
            content()
        }
        .textFieldStyle(.roundedBorder).font(.system(size: 13))
        .toggleStyle(.checkbox)
    }

    private var aiSuggestionsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                // Never the sparkle icon (Kika's rule for every app).
                Image(systemName: "lightbulb")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 12))
                Text("AI Suggestions")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                if hasGeneratedAISuggestion {
                    Text("Generated")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.green)
                }
                Spacer()
                if isGeneratingAI {
                    ProgressView()
                        .scaleEffect(0.5)
                        .frame(width: 16, height: 16)
                } else {
                    Button(hasGeneratedAISuggestion ? "Re-generate" : "Generate with AI") {
                        generateAI()
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 12))
                    .foregroundStyle(aiAvailable ? .purple : .secondary)
                    .disabled(!aiAvailable)
                }
            }

            if let unavailable = aiUnavailableReason {
                Label(unavailable, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
                Text("Fills use cases, a note, and tags on-device with Apple Intelligence. Nothing leaves this Mac.")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }

            if !aiSuggestion.isEmpty {
                Text(aiSuggestion)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.purple.opacity(0.04))
                    )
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
        return existingProjects.first { GitHubRepositoryURL.dedupKey(for: $0.githubURL) == key }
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
            personalNote: personalNote.trimmingCharacters(in: .whitespaces),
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
