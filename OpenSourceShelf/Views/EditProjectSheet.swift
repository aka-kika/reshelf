import SwiftUI

struct EditProjectSheet: View {
    let project: ToolProject
    @Binding var isPresented: Bool

    @Environment(\.modelContext) private var modelContext

    @State private var name: String
    @State private var githubURL: String
    @State private var websiteURL: String
    @State private var category: String
    @State private var shortDescription: String
    @State private var longDescription: String
    @State private var status: ProjectStatus
    @State private var tagsText: String
    @State private var useCasesText: String
    @State private var notes: String
    @State private var personalNote: String
    @State private var stars: String
    @State private var license: String
    @State private var isLocalFirst: Bool
    @State private var isSelfHosted: Bool

    init(project: ToolProject, isPresented: Binding<Bool>) {
        self.project = project
        self._isPresented = isPresented
        self._name = State(initialValue: project.name)
        self._githubURL = State(initialValue: project.githubURL)
        self._websiteURL = State(initialValue: project.websiteURL)
        self._category = State(initialValue: project.category)
        self._shortDescription = State(initialValue: project.shortDescription)
        self._longDescription = State(initialValue: project.longDescription)
        self._status = State(initialValue: project.status)
        self._tagsText = State(initialValue: project.tags.joined(separator: ", "))
        self._useCasesText = State(initialValue: project.useCases.joined(separator: "\n"))
        self._notes = State(initialValue: project.notes)
        self._personalNote = State(initialValue: project.personalNote)
        self._stars = State(initialValue: project.stars)
        self._license = State(initialValue: project.license)
        self._isLocalFirst = State(initialValue: project.isLocalFirst)
        self._isSelfHosted = State(initialValue: project.isSelfHosted)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Edit Repo")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Button("Cancel") { isPresented = false }
                    .buttonStyle(.borderless)
                    .font(.system(size: 13))
                Button("Save") { saveChanges() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .font(.system(size: 13))
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    field("Name") {
                        TextField("Repo name", text: $name)
                    }
                    field("Links") {
                        TextField("GitHub URL", text: $githubURL)
                        TextField("Website URL", text: $websiteURL)
                    }
                    HStack(spacing: 16) {
                        field("Category") {
                            // The picker, not free text: a typo or a case
                            // difference would drop the repo from every
                            // sidebar category (they match exact titles).
                            CategoryMenuPicker(selection: $category)
                        }
                        field("Status") {
                            Picker("", selection: $status) {
                                ForEach(ProjectStatus.allCases, id: \.self) { s in
                                    Text(s.displayName).tag(s)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .frame(width: 110)
                        }
                    }
                    field("Description") {
                        TextField("Short description", text: $shortDescription)
                        TextEditor(text: $longDescription)
                            .frame(height: 60)
                            .overlay(alignment: .topLeading) {
                                if longDescription.isEmpty {
                                    Text("Long description…")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.tertiary)
                                        .padding(.top, 8)
                                        .padding(.leading, 4)
                                        .allowsHitTesting(false)
                                }
                            }
                    }
                    field("Metadata") {
                        TextField("Stars (e.g. 18.2k)", text: $stars)
                        TextField("License (e.g. MIT)", text: $license)
                    }
                    field("Use Cases") {
                        Text("Practical ways this tool fits into real workflows. One per line.")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                            .padding(.bottom, 2)
                        TextEditor(text: $useCasesText)
                            .frame(height: 80)
                            .overlay(alignment: .topLeading) {
                                if useCasesText.isEmpty {
                                    Text("Build internal admin panels\nPrototype data models\nReplace spreadsheets for team workflows")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.tertiary)
                                        .padding(.top, 8)
                                        .padding(.leading, 4)
                                        .allowsHitTesting(false)
                                }
                            }
                    }
                    field("Tags (comma-separated)") {
                        TextField("database, self-hosted, local-first", text: $tagsText)
                    }
                    field("Notes") {
                        TextEditor(text: $notes)
                            .frame(height: 80)
                            .overlay(alignment: .topLeading) {
                                if notes.isEmpty {
                                    Text("Personal observations, setup tips, integration ideas…")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.tertiary)
                                        .padding(.top, 8)
                                        .padding(.leading, 4)
                                        .allowsHitTesting(false)
                                }
                            }
                    }
                    field("Why I Saved This") {
                        TextEditor(text: $personalNote)
                            .frame(height: 50)
                            .overlay(alignment: .topLeading) {
                                if personalNote.isEmpty {
                                    Text("The reason you saved this…")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.tertiary)
                                        .padding(.top, 8)
                                        .padding(.leading, 4)
                                        .allowsHitTesting(false)
                                }
                            }
                    }
                    field("Flags") {
                        Toggle("Local-First", isOn: $isLocalFirst)
                        Toggle("Self-Hosted", isOn: $isSelfHosted)
                    }
                }
                .padding(20)
            }
        }
        .frame(width: 500, height: 720)
    }

    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            content()
        }
        .textFieldStyle(.roundedBorder)
        .font(.system(size: 13))
        .toggleStyle(.checkbox)
    }

    private func saveChanges() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }
        let oldLink = project.githubURL
        project.name = trimmedName
        project.githubURL = WebLink.normalized(githubURL)
        // Another repo: its owner's icon and its GitHub info, not the old one's
        // (review 21 Dec: the old owner's icon stayed for good).
        let linkChanged = GitHubRepositoryURL.dedupKey(for: project.githubURL) != GitHubRepositoryURL.dedupKey(for: oldLink)
        let ownerChanged = GitHubRepositoryURL.ownerAndRepo(from: project.githubURL)?.owner.lowercased()
            != GitHubRepositoryURL.ownerAndRepo(from: oldLink)?.owner.lowercased()
        if ownerChanged { project.iconData = nil }
        project.websiteURL = WebLink.normalized(websiteURL)
        project.category = category.trimmingCharacters(in: .whitespaces)
        project.shortDescription = shortDescription.trimmingCharacters(in: .whitespaces)
        project.longDescription = longDescription
        project.status = status
        project.tags = tagsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        project.useCases = useCasesText.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        project.notes = notes.trimmingCharacters(in: .whitespaces)
        project.personalNote = personalNote.trimmingCharacters(in: .whitespaces)
        project.stars = stars.trimmingCharacters(in: .whitespaces)
        project.license = license.trimmingCharacters(in: .whitespaces)
        project.isLocalFirst = isLocalFirst
        project.isSelfHosted = isSelfHosted
        // Stay open on a failed save: the edits are still in the form to
        // retry. The model goes back to what is on disk, so Cancel after a
        // failed save doesn't leave the edit showing until the next launch.
        guard CatalogSave.save(modelContext, "your changes to \(trimmedName)") else {
            modelContext.rollback()
            return
        }
        if ownerChanged { IconFetcher.fetch(for: project, in: modelContext) }
        if linkChanged { CatalogCaptureIntelligenceService.upsertFromCatalogSave(project) }
        isPresented = false
    }
}

/// The main category as a menu of the sidebar taxonomy — a typed name the
/// sidebar doesn't know would leave the repo in no category at all. A stored
/// custom value stays selectable so opening this never silently changes it.
struct CategoryMenuPicker: View {
    @Binding var selection: String

    var body: some View {
        Picker("", selection: $selection) {
            Text("None").tag("")
            if isCustom {
                Text(selection).tag(selection)
            }
            Divider()
            ForEach(SidebarItem.assignableCategoryTitles, id: \.self) { title in
                Text(title).tag(title)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
    }

    private var isCustom: Bool {
        !selection.isEmpty && !SidebarItem.assignableCategoryTitles.contains(selection)
    }
}
