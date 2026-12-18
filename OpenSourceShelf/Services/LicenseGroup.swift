import AppKit

/// One license rule in four groups, the same wording in the app and the
/// agent skill (Kika, 29 Nov: "It must be following rules!"). Cloning to read
/// is fine in every group; what a group allows is copying its code. The
/// skill's shelf.py license_group mirrors this (Tests/LicenseAgree).
enum LicenseGroup: Equatable {
    case permissive, shareAlike, limitedUse, noClearLicense

    /// A license name reshelf does not know is not guessed: no clear license.
    static func of(_ license: String) -> LicenseGroup {
        LicenseInfo.lookup(license)?.strictness.group ?? .noClearLicense
    }

    var title: String {
        switch self {
        case .permissive: "Permissive"
        case .shareAlike: "Share-alike"
        case .limitedUse: "Limited use"
        case .noClearLicense: "No clear license"
        }
    }

    /// What the group lets you do with the code, in one plain line.
    var rule: String {
        switch self {
        case .permissive:
            "Fine to reuse. Keep its copyright notice and license text with the code."
        case .shareAlike:
            "Read and learn. Its code goes only into a project under a license that allows it."
        case .limitedUse:
            "Read and learn only. Its license limits use; reuse needs the author's permission."
        case .noClearLicense:
            "Read only. Don't copy its code; the author can add a license."
        }
    }

    /// Every group but permissive asks once before a clone; not a setting.
    var confirmsClone: Bool { self != .permissive }

    /// The rule for this license: a license reshelf does not know (or GitHub
    /// could not match) is told so, never "the author can add a license"
    /// (review L1). It is read only until its LICENSE file says otherwise.
    static func rule(for license: String) -> String {
        let group = of(license)
        if group == .noClearLicense && !LicenseInfo.isMissing(license) {
            return "reshelf does not know this license. Read its LICENSE file; until then, read only."
        }
        return group.rule
    }

    /// The line beside every clone: the license, its group, the rule.
    static func cloneLine(for license: String) -> String {
        let name = license.trimmingCharacters(in: .whitespacesAndNewlines)
        let group = of(license)
        if LicenseInfo.isMissing(license) { return "No license: \(group.rule)" }
        if group == .noClearLicense {
            let shown = name.uppercased() == "NOASSERTION" || name.lowercased() == "other" ? "Unclear license" : name
            return "\(shown): \(rule(for: license))"
        }
        return "\(name): \(group.title.lowercased()). \(group.rule)"
    }

    /// The group's rule in a few words, for the right-click menu.
    var shortRule: String {
        switch self {
        case .permissive: "fine to reuse"
        case .shareAlike: "reuse only if licenses fit"
        case .limitedUse: "read and learn only"
        case .noClearLicense: "read only"
        }
    }

    /// The license under Clone Repo in the right-click menu, one short line
    /// ("MIT · fine to reuse"). The full rule stays in the inspector and in the
    /// ask before a clone (Kika, 18 Dec: the full rule was too much for a menu).
    static func menuLine(for license: String) -> String {
        let group = of(license)
        let name = displayName(for: license)
        if group == .noClearLicense, !LicenseInfo.isMissing(license), !isUnclear(license) {
            return "\(name) · unknown license, \(group.shortRule)"
        }
        return "\(name) · \(group.shortRule)"
    }

    /// The license as people read it: "No license" for none, "Unclear
    /// license" for GitHub's NOASSERTION or "other", else its own name. The
    /// inspector and the right-click menu say the same (review 18 Dec).
    static func displayName(for license: String) -> String {
        if LicenseInfo.isMissing(license) { return "No license" }
        if isUnclear(license) { return "Unclear license" }
        return license.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isUnclear(_ license: String) -> Bool {
        let name = license.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return name == "noassertion" || name == "other"
    }
}

/// Before cloning a share-alike or unclear repo: say the rule, then clone on
/// Clone. Always asked, whatever Settings says about the inspector's warning.
@MainActor
enum CloneLicenseConfirm {
    static func allows(name: String, license: String) -> Bool {
        let group = LicenseGroup.of(license)
        guard group.confirmsClone else { return true }
        let alert = NSAlert()
        alert.messageText = "Clone \(name) to read?"
        alert.informativeText = "Cloning to read is fine. " + LicenseGroup.cloneLine(for: license)
        alert.addButton(withTitle: "Clone")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }
}
