import SwiftUI

// MARK: - License explainer

/// How permissive vs. restrictive a license is, in plain terms.
enum LicenseStrictness {
    case permissive       // MIT, Apache, BSD, ISC…
    case publicDomain     // CC0, Unlicense
    case weakCopyleft     // MPL, LGPL, EPL — share changes to the covered files
    case strongCopyleft   // GPL, AGPL — your whole project must be open-sourced
    case restricted       // BUSL and friends — source-available, usage restricted
    case noLicense        // none found, or GitHub couldn't tell (NOASSERTION)
    case unknown

    /// Lower is freer: of two licenses to choose from, the freer one counts.
    var choiceRank: Int {
        switch self {
        case .permissive, .publicDomain: 0
        case .weakCopyleft: 1
        case .strongCopyleft: 2
        case .restricted: 3
        case .noLicense, .unknown: 4
        }
    }

    var label: String {
        switch self {
        case .permissive: "Permissive"
        case .publicDomain: "Public domain"
        case .weakCopyleft: "Weak copyleft"
        case .strongCopyleft: "Strong copyleft"
        case .restricted: "Source-available"
        case .noLicense: "No clear license"
        case .unknown: "Unrecognized"
        }
    }

    var color: Color {
        switch self {
        case .permissive, .publicDomain: .green
        case .weakCopyleft: .yellow
        case .strongCopyleft: .orange
        case .restricted, .noLicense: .red
        case .unknown: .gray
        }
    }

    /// Kika's groups (29 Nov), the same as the agent skill's license_group.
    var group: LicenseGroup {
        switch self {
        case .permissive, .publicDomain: .permissive
        case .weakCopyleft, .strongCopyleft: .shareAlike
        case .restricted: .limitedUse
        case .noLicense, .unknown: .noClearLicense
        }
    }

    /// Copyleft, source-available, missing and unrecognized licenses warrant a heads-up before reusing the code.
    var requiresCaution: Bool {
        self == .weakCopyleft || self == .strongCopyleft || self == .restricted || self == .noLicense
            || self == .unknown
    }
}

/// Plain-language explainer for a software license. Not legal advice — a friendly
/// summary so you know what a repo's license lets you do before you reuse its code.
struct LicenseInfo {
    /// Settings → General → License warnings (inspector caution banner).
    static let warnStorageKey = "reshelf.warnOnStrictLicense"

    let name: String
    let strictness: LicenseStrictness
    let summary: String
    let allowed: [String]
    let mustDo: [String]
    let takeaway: String

    /// Match from a stored license string (SPDX id, GitHub's full name, or what
    /// was typed in). Exact, case-insensitive and by whole words, never by
    /// substring ("permit" is not MIT). Anything else non-empty is `unrecognized`.
    /// " or " between two licenses, not before "later" or "any later".
    private static let choiceSplit = try! Regex(#"\s+or\s+(?!later\b|any\b)"#)

    /// Remembered per text (21 Dec): the table asks three or four times for
    /// every row it draws, and a shelf has a few dozen license texts.
    static func lookup(_ raw: String) -> LicenseInfo? {
        lookupCache.value(for: raw) { uncachedLookup(raw) }
    }

    private static let lookupCache = LookupCache()

    private final class LookupCache: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [String: LicenseInfo?] = [:]

        func value(for key: String, make: () -> LicenseInfo?) -> LicenseInfo? {
            lock.lock()
            if let hit = values[key] { lock.unlock(); return hit }
            lock.unlock()
            let made = make()
            lock.lock()
            values[key] = made
            lock.unlock()
            return made
        }
    }

    private static func uncachedLookup(_ raw: String) -> LicenseInfo? {
        let k = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if isMissing(raw) { return missing }
        if k == "noassertion" || k == "other" { return unclear }
        // A choice of licenses ("MIT OR GPL-3.0"): the user may take either,
        // so the least strict one names it, in any order (review C, M29).
        // "or later" and "or any later version" are not a choice.
        let choices = k.replacing(choiceSplit, with: "\u{1F}").split(separator: "\u{1F}")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "() ")) }
            .filter { !$0.isEmpty }
        if choices.count > 1 {
            let found = choices.map { lookup($0) ?? unrecognized($0) }
            return found.min { $0.strictness.choiceRank < $1.strictness.choiceRank } ?? unrecognized(raw)
        }
        // Words that limit use win over any license name in front of them
        // ("MIT with Commons Clause", "CC-BY-NC-4.0", "PolyForm Noncommercial").
        let tokens = Set(k.split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init))
        if !tokens.isDisjoint(with: limitingWords) || (tokens.contains("commons") && tokens.contains("clause")) {
            return limited(raw)
        }
        // Two licenses that both apply: not guessed (review L5).
        if tokens.contains("and") && k.contains(" and ") && !k.contains("general") { return unrecognized(raw) }
        // BSL-1.0 is Boost; "BSL 1.1" is the Business Source License.
        if k.range(of: #"^bsl[ -]?1\.0"#, options: .regularExpression) != nil { return boost }
        if k.range(of: #"^bsl[ -]?1\.1"#, options: .regularExpression) != nil { return busl }
        let words = keyWords(k)
        if let info = byName[words.joined(separator: " ")] { return info }
        // "Do What The F*ck You Want To Public License" (the * splits a word).
        if words.starts(with: ["do", "what"]) { return wtfpl }
        // Variants and expressions of a known id: "GPL-2.0 WITH Classpath-exception",
        // "MPL-2.0-no-copyleft-exception", "MIT OR Apache-2.0" (the first one names it).
        if let first = words.first, let info = byID[first] { return info }
        return unrecognized(raw)
    }

    /// Lowercased words without versions and filler: "GNU General Public License
    /// v3.0 or later" → ["general", "public"], "GPLv3" → ["gpl"], "Apache-2.0" → ["apache"].
    static func keyWords(_ k: String) -> [String] {
        let filler: Set<String> = ["the", "license", "licence", "version", "only", "or",
                                   "later", "and", "any", "gnu", "international", "universal"]
        return k.split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "." || $0 == "+") })
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".+")) }
            .compactMap { word -> String? in
                if word.isEmpty || filler.contains(word) { return nil }
                if byID[word] != nil { return word }
                // A bare version ("2.0", "v3", "1.3c") goes; "gplv3" / "mpl2" keep the id.
                if word.range(of: #"^v?\d+(\.\d+)*[a-z]?$"#, options: .regularExpression) != nil { return nil }
                if let r = word.range(of: #"v?\d+(\.\d+)*$"#, options: .regularExpression),
                   byID[String(word[..<r.lowerBound])] != nil {
                    return String(word[..<r.lowerBound])
                }
                return word
            }
    }

    /// SPDX ids (and short names) by their first word.
    static let byID: [String: LicenseInfo] = [
        "mit": mit, "expat": mit, "x11": mit, "apache": apache, "bsd": bsd, "0bsd": bsd,
        "ncsa": bsd, "isc": isc, "zlib": zlib, "gpl": gpl, "agpl": agpl, "lgpl": lgpl,
        "mpl": mpl, "epl": epl, "eupl": eupl, "busl": busl, "boost": boost,
        "postgresql": postgresql, "wtfpl": wtfpl, "unlicense": publicDomain, "cc0": publicDomain,
        "sspl": sspl, "elastic": sspl, "polyform": sspl,
    ]

    /// Words in a license name that limit what you may do with the code:
    /// non-commercial, no derivatives, source-available (review L2, L5).
    static let limitingWords: Set<String> = [
        "nc", "nd", "noncommercial", "noderivatives", "sspl", "elastic", "polyform",
        "proprietary",
    ]

    /// Full names and multi-word ids, after `keyWords`.
    static let byName: [String: LicenseInfo] = [
        "general public": gpl, "gpl": gpl,
        "affero general public": agpl,
        "lesser general public": lgpl, "library general public": lgpl,
        "mozilla public": mpl, "eclipse public": epl,
        "european union public": eupl,
        "boost software": boost, "business source": busl,
        "apache software": apache,
        "public domain": publicDomain, "creative commons zero": publicDomain,
        "cc by": ccBy, "creative commons attribution": ccBy,
        "cc by sa": ccBySA, "creative commons attribution sharealike": ccBySA,
        "server side public": sspl, "elastic": sspl,
    ]

    static let ccBySA = LicenseInfo(
        name: "CC-BY-SA", strictness: .weakCopyleft,
        summary: "Creative Commons share-alike: you may change and share it, with credit, under the same license.",
        allowed: ["Commercial use", "Modify", "Distribute"],
        mustDo: ["Credit the author", "Share changes under CC-BY-SA"],
        takeaway: "Fine for docs and images with credit, shared alike; rarely used for code.")

    static let sspl = LicenseInfo(
        name: "SSPL / Elastic / PolyForm", strictness: .restricted,
        summary: "Source-available: you may read it, but the license limits running it as a service or using it commercially.",
        allowed: ["Read and learn from it"],
        mustDo: ["Read the repo's LICENSE for what is allowed", "Ask the author before reusing code"],
        takeaway: "Read and learn only; reuse needs the author's permission.")

    /// A license that limits use, by its name (non-commercial, no derivatives,
    /// Commons Clause): its own name, the limited-use card.
    static func limited(_ raw: String) -> LicenseInfo {
        LicenseInfo(
            name: raw.trimmingCharacters(in: .whitespacesAndNewlines), strictness: .restricted,
            summary: "This license limits use (commercial use, changed copies or running it as a service).",
            allowed: ["Read and learn from it"],
            mustDo: ["Read the repo's LICENSE for what is allowed", "Ask the author before reusing code"],
            takeaway: "Read and learn only; reuse needs the author's permission.")
    }

    static let mit = LicenseInfo(
        name: "MIT", strictness: .permissive,
        summary: "Short and very permissive — do almost anything as long as you keep the copyright notice.",
        allowed: ["Commercial use", "Modify", "Distribute", "Private use", "Sublicense"],
        mustDo: ["Keep the copyright + license notice"],
        takeaway: "Safe in closed-source and commercial projects. Just keep the notice.")

    static let apache = LicenseInfo(
        name: "Apache-2.0", strictness: .permissive,
        summary: "Permissive like MIT, with an explicit patent grant.",
        allowed: ["Commercial use", "Modify", "Distribute", "Private use", "Patent use"],
        mustDo: ["Keep notices + the license", "State significant changes you made"],
        takeaway: "Safe for commercial/closed use; note files you changed. Patent-friendly.")

    static let bsd = LicenseInfo(
        name: "BSD", strictness: .permissive,
        summary: "Permissive. The 3-clause variant also forbids using the authors' names to endorse your product.",
        allowed: ["Commercial use", "Modify", "Distribute", "Private use"],
        mustDo: ["Keep the copyright + license notice"],
        takeaway: "Like MIT — fine for closed-source/commercial; keep the notice.")

    static let isc = LicenseInfo(
        name: "ISC", strictness: .permissive,
        summary: "A simplified, MIT-equivalent permissive license.",
        allowed: ["Commercial use", "Modify", "Distribute", "Private use"],
        mustDo: ["Keep the copyright + license notice"],
        takeaway: "Treat it like MIT.")

    static let boost = LicenseInfo(
        name: "Boost (BSL-1.0)", strictness: .permissive,
        summary: "Very permissive; no notice required when you distribute only binaries.",
        allowed: ["Commercial use", "Modify", "Distribute", "Private use"],
        mustDo: ["Keep the license when distributing source"],
        takeaway: "Very permissive — common in C++. Safe for commercial use.")

    /// GitHub reports no license at all (stored as "" or "none"). Callers only
    /// ask about repos that have a GitHub URL, so "" means "checked, none found".
    /// The one test for it in the app (review C, M42).
    static func isMissing(_ raw: String) -> Bool {
        let k = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return k.isEmpty || k == "none"
    }

    static let missing = LicenseInfo(
        name: "No license", strictness: .noLicense,
        summary: "GitHub found no license file. Without one, the author keeps all rights by default — the code is visible, but you have no permission to copy or reuse it.",
        allowed: ["Read and learn from it", "Fork on GitHub (GitHub's terms)"],
        mustDo: ["Don't copy its code into your project", "Ask the author to add a license if you want to reuse it"],
        takeaway: "Study only. Reusing code without a license is not allowed.")

    static let unclear = LicenseInfo(
        name: "Unclear license", strictness: .noLicense,
        summary: "The repo has a license file GitHub couldn't match to a known license — often a custom or modified one, sometimes with limits on commercial use.",
        allowed: ["Read and learn from it"],
        mustDo: ["Read the repo's LICENSE file before reusing any code"],
        takeaway: "Check the LICENSE file yourself before borrowing code.")

    static let zlib = LicenseInfo(
        name: "zlib", strictness: .permissive,
        summary: "Permissive; just don't misrepresent who wrote it.",
        allowed: ["Commercial use", "Modify", "Distribute", "Private use"],
        mustDo: ["Don't claim you wrote the original", "Keep the notice in source"],
        takeaway: "Permissive and simple — fine for commercial use.")

    static let publicDomain = LicenseInfo(
        name: "Public domain (CC0 / Unlicense)", strictness: .publicDomain,
        summary: "Effectively no conditions at all — the author waived their rights.",
        allowed: ["Commercial use", "Modify", "Distribute", "Private use", "No attribution required"],
        mustDo: ["Nothing"],
        takeaway: "Do whatever you want; attribution isn't even required.")

    static let mpl = LicenseInfo(
        name: "MPL-2.0", strictness: .weakCopyleft,
        summary: "File-level copyleft: changes to MPL-covered files stay open, but you can combine them with proprietary code.",
        allowed: ["Commercial use", "Modify", "Distribute", "Private use", "Combine with closed-source"],
        mustDo: ["Keep MPL-covered files open-source & share their source", "Keep notices"],
        takeaway: "OK inside commercial apps — but edits to the MPL files themselves must be shared.")

    static let lgpl = LicenseInfo(
        name: "LGPL", strictness: .weakCopyleft,
        summary: "Lets proprietary software link the library, but changes to the library must be shared and users must be able to relink it.",
        allowed: ["Commercial use", "Modify", "Distribute", "Link from closed-source"],
        mustDo: ["Share changes to the library", "Allow relinking (dynamic linking)", "Keep notices"],
        takeaway: "Usable in closed apps if you link (not fork) the library and share library changes.")

    static let epl = LicenseInfo(
        name: "EPL-2.0", strictness: .weakCopyleft,
        summary: "File-level copyleft similar to MPL, common in the Java/Eclipse world.",
        allowed: ["Commercial use", "Modify", "Distribute", "Combine with closed-source"],
        mustDo: ["Keep EPL-covered files open & share their source", "Keep notices"],
        takeaway: "OK in commercial apps; changes to the EPL files must be shared.")

    static let gpl = LicenseInfo(
        name: "GPL", strictness: .strongCopyleft,
        summary: "Strong copyleft: if you distribute software that includes GPL code, the whole work must be GPL and source-available.",
        allowed: ["Commercial use", "Modify", "Distribute", "Patent use (GPLv3)"],
        mustDo: ["Open-source your whole project under GPL", "Disclose source", "State changes", "Keep notices"],
        takeaway: "Great to learn from. But shipping a product that includes GPL code means your product must be GPL (open source).")

    static let busl = LicenseInfo(
        name: "BUSL-1.1", strictness: .restricted,
        summary: "Source-available, not open-source: production use is restricted until a per-version change date, when it converts to an open license (often Apache/GPL).",
        allowed: ["Read and learn from it", "Use it freely after the change date"],
        mustDo: ["Avoid restricted production use (often: don't run a competing service)", "Check the repo's LICENSE for the exact grant + change date"],
        takeaway: "Fine to study and self-host non-commercially, but read the terms before shipping anything on it — it's not a normal open-source license.")

    static let postgresql = LicenseInfo(
        name: "PostgreSQL", strictness: .permissive,
        summary: "Short and permissive, like MIT or BSD — the license of the PostgreSQL database.",
        allowed: ["Commercial use", "Modify", "Distribute", "Private use"],
        mustDo: ["Keep the copyright + license notice"],
        takeaway: "Treat it like MIT.")

    static let wtfpl = LicenseInfo(
        name: "WTFPL", strictness: .permissive,
        summary: "A joke-style license that says you can do whatever you want with the code.",
        allowed: ["Commercial use", "Modify", "Distribute", "Private use"],
        mustDo: ["Nothing"],
        takeaway: "Effectively no conditions. Some companies avoid it because it isn't written like a real license.")

    static let ccBy = LicenseInfo(
        name: "CC-BY", strictness: .permissive,
        summary: "Creative Commons Attribution: reuse it freely, even commercially, as long as you credit the author. It's made for writing, images and data, not code — it says nothing about source or patents.",
        allowed: ["Commercial use", "Modify", "Share"],
        mustDo: ["Credit the author and link the license", "Say if you changed it"],
        takeaway: "Fine for docs, images and data with credit. For code, check whether the code itself has a software license.")

    static let eupl = LicenseInfo(
        name: "EUPL-1.2", strictness: .strongCopyleft,
        summary: "The European Union's copyleft license: if you share a changed version, or run it as an online service for others, its source must stay open under the EUPL or a listed compatible license (such as GPL).",
        allowed: ["Commercial use", "Modify", "Distribute", "Relicense under a listed compatible license"],
        mustDo: ["Share the source of changed versions, also when offered over a network", "Keep notices", "State changes"],
        takeaway: "Treat it like GPL: great to learn from, but shipping its code means opening your source.")

    /// A license reshelf has no explainer for. Shown instead of nothing.
    static func unrecognized(_ raw: String) -> LicenseInfo {
        LicenseInfo(
            name: "Unrecognized license", strictness: .unknown,
            summary: "\"\(raw.trimmingCharacters(in: .whitespacesAndNewlines))\" isn't a license reshelf knows, so it can't say what it allows.",
            allowed: ["Read and learn from it"],
            mustDo: ["Read the repo's LICENSE file before reusing any code"],
            takeaway: "Unrecognized license: read the LICENSE file.")
    }

    static let agpl = LicenseInfo(
        name: "AGPL-3.0", strictness: .strongCopyleft,
        summary: "GPL plus a network clause — even offering it as a web service to others triggers the share-source requirement.",
        allowed: ["Commercial use", "Modify", "Distribute"],
        mustDo: ["Open-source your whole project under AGPL — including when offered over a network", "Disclose source", "State changes"],
        takeaway: "The strictest common license. Reusing its code in a product or SaaS means releasing your source under AGPL. Perfect to study; be very careful about reuse.")
}

/// The open-source work reshelf ships with, for About > Acknowledgements.
struct PackageLicense: Identifiable {
    let name: String
    let what: String
    /// `<file>.txt` in the bundle's `licenses` folder: the package's own LICENSE.
    var file: String?
    var id: String { name }

    static let folder = "licenses"

    static let all = [
        PackageLicense(name: "GRDB", what: "Keeps the GitHub details of your repos. By Gwendal Roué, MIT License.", file: "GRDB"),
        PackageLicense(name: "Sparkle", what: "Updates the app. By the Sparkle Project, MIT License.", file: "Sparkle"),
        PackageLicense(name: "Git logo", what: "The All Repos icon. By Jason Long, Creative Commons Attribution 3.0, used unchanged in one color."),
    ]

    func text(in bundle: Bundle = .main) -> String? {
        guard let file, let url = bundle.url(forResource: file, withExtension: "txt", subdirectory: Self.folder),
              let raw = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return Self.unwrapped(raw)
    }

    /// License files break their lines at 80 characters; in a narrower sheet
    /// that leaves ragged halves. Long lines run on, every word stays.
    static func unwrapped(_ raw: String) -> String {
        var out = ""
        let lines = raw.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        for (i, line) in lines.enumerated() {
            out += line
            guard i + 1 < lines.count else { break }
            let next = lines[i + 1]
            let nextIsItem = next.range(of: #"^\d+\. "#, options: .regularExpression) != nil
            out += line.count >= 50 && !next.isEmpty && !nextIsItem && !line.hasSuffix(":") ? " " : "\n"
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
