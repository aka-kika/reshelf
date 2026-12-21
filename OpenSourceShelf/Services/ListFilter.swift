import Foundation

/// The Language filter next to Sort (round 3, Kika 11 Nov: "a dropdown like
/// GitHub's", with "UI only" in the same list). One setting for every list,
/// like Sort; it narrows what the sidebar, search or fits already picked.
/// Languages come from GitHub's metadata reshelf saved (`RepoFacts`). The
/// License title has the same kind of menu (Kika, 21 Dec): a license by the
/// name the list shows (`LicenseGroup.displayName`).
struct ListFilter: Equatable {
    static let languageKey = "reshelf.listLanguage"
    static let uiOnlyKey = "reshelf.listUIOnly"
    static let licenseKey = "reshelf.listLicense"

    /// "" = any language.
    var language: String = ""
    var uiOnly: Bool = false
    /// "" = any license; else a shown name ("MIT", "No license").
    var license: String = ""

    var isActive: Bool { !language.isEmpty || uiOnly || !license.isEmpty }

    /// The header and empty-state name: "Swift", "UI", "Swift · MIT · UI".
    var title: String {
        [language, license, uiOnly ? "UI" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// A repo's license as the list shows it.
    static func license(of project: ToolProject) -> String {
        LicenseGroup.displayName(for: project.license)
    }

    /// GitHub's main language for a shelf repo, or "" when reshelf has none.
    static func language(of project: ToolProject, facts: [String: RepoFacts]) -> String {
        guard !project.githubURL.isEmpty else { return "" }
        return facts[GitHubRepositoryURL.cachedDedupKey(for: project.githubURL)]?.language ?? ""
    }

    /// The languages in a list, most repos first, then by name. The picked
    /// one stays in the menu (with 0) when this list has none of it.
    static func counts(_ projects: [ToolProject], facts: [String: RepoFacts],
                       keeping picked: String = "") -> [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        var spelling: [String: String] = [:]
        for project in projects {
            let lang = language(of: project, facts: facts)
            guard !lang.isEmpty else { continue }
            counts[lang.lowercased(), default: 0] += 1
            if spelling[lang.lowercased()] == nil { spelling[lang.lowercased()] = lang }
        }
        // The picked one keeps its own spelling (the menu's tick matches it
        // exactly), and stays listed with 0 when this list has none.
        if !picked.isEmpty {
            if counts[picked.lowercased()] == nil { counts[picked.lowercased()] = 0 }
            spelling[picked.lowercased()] = picked
        }
        return counts.map { (name: spelling[$0.key] ?? $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
    }

    /// Everything the list header needs, in one pass with one key lookup per
    /// repo (review: four passes per redraw re-read every link).
    struct Outcome {
        var visible: [ToolProject] = []
        /// The languages among the repos UI Only and the license let through.
        var languages: [(name: String, count: Int)] = []
        /// The licenses among the repos UI Only and the language let through.
        var licenses: [(name: String, count: Int)] = []
        /// UI-marked repos among those the language lets through.
        var uiCount = 0
    }

    /// Whether this filter lets one repo through (a jump to a repo clears a
    /// filter that would hide it, review 18 Dec).
    func keeps(_ project: ToolProject, facts: [String: RepoFacts]) -> Bool {
        let lang = Self.language(of: project, facts: facts)
        let langOK = language.isEmpty || lang.caseInsensitiveCompare(language) == .orderedSame
        let licenseOK = license.isEmpty || Self.license(of: project) == license
        return langOK && licenseOK && (!uiOnly || project.likesUI)
    }

    func evaluate(_ projects: [ToolProject], facts: [String: RepoFacts]) -> Outcome {
        var out = Outcome()
        var counts: [String: Int] = [:]
        var spelling: [String: String] = [:]
        var licenseCounts: [String: Int] = [:]
        for project in projects {
            let lang = Self.language(of: project, facts: facts)
            let shownLicense = Self.license(of: project)
            let langOK = language.isEmpty || lang.caseInsensitiveCompare(language) == .orderedSame
            let licenseOK = license.isEmpty || shownLicense == license
            let uiOK = !uiOnly || project.likesUI
            if langOK, licenseOK, uiOK { out.visible.append(project) }
            if langOK, licenseOK, project.likesUI { out.uiCount += 1 }
            if uiOK, licenseOK, !lang.isEmpty {
                counts[lang.lowercased(), default: 0] += 1
                if spelling[lang.lowercased()] == nil { spelling[lang.lowercased()] = lang }
            }
            if uiOK, langOK { licenseCounts[shownLicense, default: 0] += 1 }
        }
        if !license.isEmpty, licenseCounts[license] == nil { licenseCounts[license] = 0 }
        out.licenses = licenseCounts.map { (name: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
        if !language.isEmpty {
            if counts[language.lowercased()] == nil { counts[language.lowercased()] = 0 }
            spelling[language.lowercased()] = language
        }
        out.languages = counts.map { (name: spelling[$0.key] ?? $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
        return out
    }
}
