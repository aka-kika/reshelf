import Foundation

var failures = 0
func expect(_ raw: String, _ name: String, _ strictness: LicenseStrictness, line: Int = #line) {
    guard let info = LicenseInfo.lookup(raw) else {
        print("FAIL line \(line): \"\(raw)\" → nil"); failures += 1; return
    }
    if info.name != name || info.strictness != strictness {
        print("FAIL line \(line): \"\(raw)\" → \(info.name) / \(info.strictness), want \(name) / \(strictness)")
        failures += 1
    }
}

// New licenses: SPDX ids and GitHub's full names.
expect("PostgreSQL", "PostgreSQL", .permissive)
expect("PostgreSQL License", "PostgreSQL", .permissive)
expect("EUPL-1.2", "EUPL-1.2", .strongCopyleft)
expect("eupl-1.1", "EUPL-1.2", .strongCopyleft)
expect("European Union Public License 1.2", "EUPL-1.2", .strongCopyleft)
expect("CC-BY-4.0", "CC-BY", .permissive)
expect("Creative Commons Attribution 4.0 International", "CC-BY", .permissive)
expect("WTFPL", "WTFPL", .permissive)
expect("Do What The F*ck You Want To Public License", "WTFPL", .permissive)

// Spelled-out AGPL and other GNU names.
expect("GNU Affero General Public License v3.0", "AGPL-3.0", .strongCopyleft)
expect("GNU AFFERO GENERAL PUBLIC LICENSE", "AGPL-3.0", .strongCopyleft)
expect("AGPL-3.0-or-later", "AGPL-3.0", .strongCopyleft)
expect("GNU AGPLv3", "AGPL-3.0", .strongCopyleft)
expect("GNU General Public License v3.0", "GPL", .strongCopyleft)
expect("GPLv2", "GPL", .strongCopyleft)
expect("GPL-2.0+", "GPL", .strongCopyleft)
expect("GPL-2.0-only WITH Classpath-exception-2.0", "GPL", .strongCopyleft)
expect("GNU Lesser General Public License v2.1", "LGPL", .weakCopyleft)
expect("LGPL-3.0-only", "LGPL", .weakCopyleft)

// Existing ones show as before.
expect("MIT", "MIT", .permissive)
expect("mit", "MIT", .permissive)
expect("MIT License", "MIT", .permissive)
expect("MIT-0", "MIT", .permissive)
expect("Apache-2.0", "Apache-2.0", .permissive)
expect("Apache License 2.0", "Apache-2.0", .permissive)
expect("Apache License, Version 2.0", "Apache-2.0", .permissive)
expect("BSD-3-Clause", "BSD", .permissive)
expect("BSD 3-Clause \"New\" or \"Revised\" License", "BSD", .permissive)
expect("0BSD", "BSD", .permissive)
expect("ISC", "ISC", .permissive)
expect("BSL-1.0", "Boost (BSL-1.0)", .permissive)
expect("Boost Software License 1.0", "Boost (BSL-1.0)", .permissive)
expect("Zlib", "zlib", .permissive)
expect("Unlicense", "Public domain (CC0 / Unlicense)", .publicDomain)
expect("The Unlicense", "Public domain (CC0 / Unlicense)", .publicDomain)
expect("CC0-1.0", "Public domain (CC0 / Unlicense)", .publicDomain)
expect("Creative Commons Zero v1.0 Universal", "Public domain (CC0 / Unlicense)", .publicDomain)
expect("Public Domain", "Public domain (CC0 / Unlicense)", .publicDomain)
expect("MPL-2.0", "MPL-2.0", .weakCopyleft)
expect("Mozilla Public License 2.0", "MPL-2.0", .weakCopyleft)
expect("EPL-2.0", "EPL-2.0", .weakCopyleft)
expect("Eclipse Public License 2.0", "EPL-2.0", .weakCopyleft)
expect("GPL-3.0", "GPL", .strongCopyleft)
expect("BUSL-1.1", "BUSL-1.1", .restricted)
expect("Business Source License 1.1", "BUSL-1.1", .restricted)
expect("MIT OR Apache-2.0", "MIT", .permissive)

// Missing / unclear stay "no clear license" (row warning, Yard Sale move).
expect("", "No license", .noLicense)
expect("  none ", "No license", .noLicense)
expect("NOASSERTION", "Unclear license", .noLicense)
expect("Other", "Unclear license", .noLicense)

// Unknown text: the "read the LICENSE file" card, never a substring guess.
for raw in ["Permitted use only", "Commercial", "Disclaimer", "Artistic-2.0", "MIT AND GPL-3.0"] {
    expect(raw, "Unrecognized license", .unknown)
}
// Licenses that limit use (review L2, L5): never offered for reuse.
for raw in ["Elastic-2.0", "SSPL-1.0", "CC-BY-NC-4.0", "Proprietary", "MIT with Commons Clause",
            "BSL 1.1", "PolyForm-Noncommercial-1.0.0"] where LicenseInfo.lookup(raw)?.strictness != .restricted {
    print("FAIL: \(raw) should limit use: \(LicenseInfo.lookup(raw)?.strictness as Any)"); failures += 1
}
expect("CC-BY-SA-4.0", "CC-BY-SA", .weakCopyleft)
expect("BSL-1.0", "Boost (BSL-1.0)", .permissive)
let u = LicenseInfo.lookup("Artistic-2.0")!
if u.takeaway != "Unrecognized license: read the LICENSE file." || !u.strictness.requiresCaution {
    print("FAIL: unrecognized card text/caution"); failures += 1
}
// A license reshelf does not know is never "the author can add a license" (review L1).
if LicenseGroup.cloneLine(for: "Artistic-2.0").contains("author can add") ||
    !LicenseGroup.cloneLine(for: "").contains("author can add") {
    print("FAIL: unknown and missing licenses need their own wording"); failures += 1
}
if LicenseInfo.lookup("Elastic-2.0")?.strictness == .noLicense {
    print("FAIL: unrecognized must not count as no clear license"); failures += 1
}
// Caution banner for the new copyleft ones.
for raw in ["EUPL-1.2", "GNU Affero General Public License v3.0"] where !(LicenseInfo.lookup(raw)!.strictness.requiresCaution) {
    print("FAIL: no caution for \(raw)"); failures += 1
}

// (The summary and exit come last, so no later check is skipped: mcode cleanup 11.)
// Every license value in Kika's catalog on 2026-10-20 (read-only count):
// none may fall into "Unrecognized" and grow a new caution banner.
for raw in ["MIT", "Apache-2.0", "NOASSERTION", "", "GPL-3.0", "AGPL-3.0", "BSD-3-Clause", "MPL-2.0",
            "GPL-2.0", "BSD-2-Clause", "none", "Unlicense", "MIT-0", "LGPL-3.0", "CC0-1.0", "BSD-3-Clause-Clear"] {
    let info = LicenseInfo.lookup(raw)
    if info?.strictness == .unknown {
        print("FAIL: real catalog value \"\(raw)\" is unrecognized"); failures += 1
    } else {
        print("PASS: real catalog value \"\(raw)\" -> \(info?.name ?? "nil")")
    }
}


// Kika's three groups (29 Nov), the same as the skill's license_group.
for (raw, want) in [("MIT", LicenseGroup.permissive), ("Apache-2.0", .permissive), ("BSD-3-Clause", .permissive),
                    ("CC0-1.0", .permissive), ("GPL-3.0", .shareAlike), ("AGPL-3.0", .shareAlike),
                    ("LGPL-3.0", .shareAlike), ("MPL-2.0", .shareAlike), ("BUSL-1.1", .limitedUse),
                    ("", .noClearLicense), ("none", .noClearLicense), ("NOASSERTION", .noClearLicense),
                    ("other", .noClearLicense), ("Custom-Thing-1.0", .noClearLicense)] {
    if LicenseGroup.of(raw) == want {
        print("PASS: group of \"\(raw)\" is \(want.title)")
    } else {
        print("FAIL: group of \"\(raw)\" is \(LicenseGroup.of(raw).title), want \(want.title)"); failures += 1
    }
}
if LicenseGroup.of("MIT").confirmsClone || !LicenseGroup.of("GPL-3.0").confirmsClone || !LicenseGroup.of("").confirmsClone {
    print("FAIL: only share-alike and no clear license ask before a clone"); failures += 1
} else { print("PASS: only share-alike and no clear license ask before a clone") }
if !LicenseGroup.cloneLine(for: "").hasPrefix("No license: Read only.") {
    print("FAIL: clone line: \(LicenseGroup.cloneLine(for: ""))"); failures += 1
} else { print("PASS: clone line names the license and the rule") }
// The right-click menu's clone line: one short line (Kika, 18 Dec).
for (raw, want) in [("MIT", "MIT · fine to reuse"),
                    ("Apache-2.0", "Apache-2.0 · fine to reuse"),
                    ("GPL-3.0", "GPL-3.0 · reuse only if licenses fit"),
                    ("BUSL-1.1", "BUSL-1.1 · read and learn only"),
                    ("", "No license · read only"),
                    ("NOASSERTION", "Unclear license · read only"),
                    ("Custom-Thing-1.0", "Custom-Thing-1.0 · unknown license, read only")] {
    let line = LicenseGroup.menuLine(for: raw)
    if line == want && !line.contains("\n") {
        print("PASS: menu line for \"\(raw)\": \(line)")
    } else {
        print("FAIL: menu line for \"\(raw)\": \(line), want \(want)"); failures += 1
    }
}
// The inspector's license name in plain words (review 18 Dec).
for (raw, want) in [("MIT", "MIT"), ("", "No license"), ("none", "No license"),
                    ("NOASSERTION", "Unclear license"), ("other", "Unclear license"),
                    (" GPL-3.0 ", "GPL-3.0")] {
    let name = LicenseGroup.displayName(for: raw)
    if name == want { print("PASS: display name for \"\(raw)\": \(name)") }
    else { print("FAIL: display name for \"\(raw)\": \(name), want \(want)"); failures += 1 }
}
if failures == 0 { print("LicenseLookup: all passed") } else { print("LicenseLookup: \(failures) failed") }
exit(failures == 0 ? 0 : 1)
