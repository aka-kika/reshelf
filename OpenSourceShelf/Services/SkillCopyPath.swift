import Foundation

/// The bundled SKILL.md names Claude Code's install folder on its `S=` line.
/// A copy saved for another agent gets its own scripts folder there instead.
enum SkillCopyPath {
    static let claudeLine = "S=~/.claude/skills/reshelf/scripts"

    /// The `S=` line for a skill saved at `folder`, quoted so a space works.
    static func line(for folder: URL) -> String {
        let scripts = folder.appendingPathComponent("scripts", isDirectory: true).path
        let tilde = (scripts as NSString).abbreviatingWithTildeInPath
        if tilde.hasPrefix("~/"), !tilde.contains(" ") { return "S=\(tilde)" }
        return "S='\(scripts.replacingOccurrences(of: "'", with: "'\\''"))'"
    }

    /// Rewrites the `S=` line in a saved copy's SKILL.md. Throws when the copy
    /// has no such line, so the user hears the copy needs its path set by hand.
    static func pointScripts(ofSkillAt folder: URL) throws {
        let skill = folder.appendingPathComponent("SKILL.md")
        let text = try String(contentsOf: skill, encoding: .utf8)
        guard let rewritten = rewrite(text, folder: folder) else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [
                NSLocalizedDescriptionKey: "The saved SKILL.md has no scripts line; set S= to \(folder.path)/scripts."
            ])
        }
        try rewritten.write(to: skill, atomically: true, encoding: .utf8)
    }

    static func rewrite(_ text: String, folder: URL) -> String? {
        guard text.contains(claudeLine) else { return nil }
        return text.replacingOccurrences(of: claudeLine, with: line(for: folder))
    }
}
