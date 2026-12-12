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

    /// The clone line for the right-click menu: each sentence on its own
    /// lines of about `width` characters, the lines of a sentence evened out,
    /// so the menu stays narrow (Kika, 12 Dec: "put the licence in new raws
    /// not 2 long lines").
    static func cloneMenuLines(for license: String, width: Int = 26) -> String {
        sentences(of: cloneLine(for: license))
            .flatMap { evenLines($0, width: width) }
            .joined(separator: "\n")
    }

    /// Splits after ". " so "MIT: permissive." keeps its own line.
    static func sentences(of text: String) -> [String] {
        var out: [String] = []
        var current = ""
        let words = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        for word in words {
            current += current.isEmpty ? word : " " + word
            if word.hasSuffix(".") {
                out.append(current)
                current = ""
            }
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    /// The fewest lines of at most `width` characters (a longer word gets a
    /// line of its own), with the words spread so the lines come out even.
    static func evenLines(_ text: String, width: Int) -> [String] {
        let words = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard !words.isEmpty else { return [] }
        func wrap(_ limit: Int) -> [String] {
            var lines: [String] = []
            var line = ""
            for word in words {
                if line.isEmpty { line = word }
                else if line.count + 1 + word.count <= limit { line += " " + word }
                else { lines.append(line); line = word }
            }
            lines.append(line)
            return lines
        }
        let fewest = wrap(width).count
        let longest = words.map(\.count).max() ?? 0
        var limit = max(longest, (text.count + fewest - 1) / fewest)
        while limit < width, wrap(limit).count > fewest { limit += 1 }
        return wrap(limit)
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
