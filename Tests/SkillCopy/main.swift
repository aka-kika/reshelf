import Foundation

var failed = false
func check(_ ok: Bool, _ what: String) { if !ok { print("FAIL: \(what)"); failed = true } }

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let skill = folder.appendingPathComponent("SKILL.md")
let before = try! String(contentsOf: skill, encoding: .utf8)
check(before.contains(SkillCopyPath.claudeLine), "the bundled SKILL.md has the Claude Code S= line")

do { try SkillCopyPath.pointScripts(ofSkillAt: folder) } catch { check(false, "rewrite threw: \(error)") }
let after = try! String(contentsOf: skill, encoding: .utf8)
check(!after.contains(SkillCopyPath.claudeLine), "the saved copy still names ~/.claude/skills")
let line = "S='\(folder.path)/scripts'"
check(after.contains(line) || after.contains("S=\((folder.path as NSString).abbreviatingWithTildeInPath)/scripts"),
      "the saved copy names its own scripts folder")

let spaced = URL(fileURLWithPath: "/tmp/a b/it's/reshelf", isDirectory: true)
check(SkillCopyPath.line(for: spaced) == "S='/tmp/a b/it'\\''s/reshelf/scripts'", "a path with a space and a quote is quoted for the shell")
let home = URL(fileURLWithPath: NSHomeDirectory() + "/agents/reshelf", isDirectory: true)
check(SkillCopyPath.line(for: home) == "S=~/agents/reshelf/scripts", "a home path is written with ~")
check(SkillCopyPath.rewrite("no line here", folder: home) == nil, "a SKILL.md without the line is reported")

if failed { exit(1) }
print("SkillCopy: all passed")
