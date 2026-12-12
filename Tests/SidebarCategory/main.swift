import SwiftData
import Foundation

// Never the real ~/reshelf/repos (second look 3): the counts read the clone
// index, and a scan of the default folder stamps clones it finds. The
// argument domain is volatile (never written to disk).
let tempCloneRoot = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("reshelf-sidebar-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: tempCloneRoot, withIntermediateDirectories: true)
UserDefaults.standard.setVolatileDomain([CloneLocation.storageKey: tempCloneRoot.path],
                                        forName: UserDefaults.argumentDomain)

var failures = 0
func check(_ name: String, _ ok: Bool) {
    print((ok ? "PASS: " : "FAIL: ") + name)
    if !ok { failures += 1 }
}

check("CLI is CLI", SidebarItem.cliTools.matchesCategory("CLI"))
check("cli matches regardless of case", SidebarItem.cliTools.matchesCategory("cli"))
check("Client is not CLI", !SidebarItem.cliTools.matchesCategory("Client"))
check("Media is Media", SidebarItem.mediaTools.matchesCategory("Media"))
check("Multimedia is not Media", !SidebarItem.mediaTools.matchesCategory("Multimedia"))
check("AI / Agent is exact", SidebarItem.agentTools.matchesCategory("AI / Agent"))
check("a longer AI name is not AI / Agent", !SidebarItem.agentTools.matchesCategory("AI / Agent tools"))

// Review C (M3 D-P6): the one-pass counts equal one filter pass per item.
do {
    let container = try! ModelContainer(for: ToolProject.self,
                                        configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let ctx = ModelContext(container)
    let categories = ["Database", "database", "AI / Agent", "ai / agent", "AI / Agent tools", "MCP", "mcp ",
                      "Local-First", "Python", "", "SwiftUI", "macOS", "MACOS", "Games", "Utility"]
    let shelves: [ProjectStatus] = [.topShelf, .collector, .yardSale]
    var projects: [ToolProject] = []
    for i in 0..<600 {
        let p = ToolProject(name: "r\(i)", githubURL: "https://github.com/o\(i)/r\(i)",
                            category: categories[i % categories.count])
        p.statusRaw = shelves[i % 3].rawValue
        if i % 7 == 0 { p.usedIn = ["Localpen"] }
        if i % 5 == 0 { p.isLocalFirst = true }
        ctx.insert(p)
        projects.append(p)
    }
    // Second look (3): the counts read the clone index; it must be a
    // temporary folder, never the real ~/reshelf/repos.
    check("the clone root is a temporary folder",
          !CloneLocation.rootURL.path.hasPrefix(FileManager.default.homeDirectoryForCurrentUser.path + "/reshelf"))
    let fast = SidebarItem.catalogCounts(projects)
    var same = true
    for item in SidebarItem.sidebarCatalogItems {
        let slow = projects.filter { item.matchesCatalogFilter($0) }.count
        if fast[item, default: 0] != slow { same = false; print("  \(item): \(fast[item, default: 0]) vs \(slow)") }
    }
    check("one-pass counts equal the per-item filters", same)
}

try? FileManager.default.removeItem(at: tempCloneRoot)
if failures > 0 { print("\(failures) failed"); exit(1) }
print("SidebarCategory: all passed")
