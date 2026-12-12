import Foundation
// Never the real ~/reshelf/repos (second look 3): any clone-index read in
// this group scans a temporary folder. The argument domain is volatile.
let testCloneRoot = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("reshelf-test-clones-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: testCloneRoot, withIntermediateDirectories: true)
UserDefaults.standard.setVolatileDomain([CloneLocation.storageKey: testCloneRoot.path],
                                        forName: UserDefaults.argumentDomain)

var failures = 0
func check(_ name: String, _ ok: Bool) { print((ok ? "PASS: " : "FAIL: ") + name); if !ok { failures += 1 } }
let all = ["Library", "My Repos", "Folders", "Categories", "Tags"]
check("All lists today's sidebar exactly", SidebarPart.sections(all, showing: SidebarPart.all) == all)
check("one part: Library, then that part", SidebarPart.sections(all, showing: "Tags") == ["Library", "Tags"])
check("Library stays on top of a part, whatever the Layout order", SidebarPart.sections(["My Repos", "Library", "Tags"], showing: "My Repos") == ["Library", "My Repos"])
check("a part hidden in Settings falls back to All", SidebarPart.sections(["Library", "Folders"], showing: "Tags") == ["Library", "Folders"])
check("a tag belongs to Tags", SidebarPart.part(of: .tag("swift")) == "Tags")
check("a repo of hers belongs to My Repos", SidebarPart.part(of: .myRepo(UUID())) == "My Repos")
check("a folder belongs to Folders", SidebarPart.part(of: .folder(UUID())) == "Folders")
check("a category belongs to Categories", SidebarPart.part(of: .builtin(SidebarItem.sidebarCategoryItems[0])) == "Categories")
check("Library rows belong to no part", SidebarPart.part(of: .builtin(.allProjects)) == nil && SidebarPart.part(of: nil) == nil)
check("a row in another shown part switches to it", SidebarPart.adopting("Tags", shown: "Folders", visible: all) == "Tags")
check("a row in a part hidden in Settings stores All, not that part (review C, M27)",
      SidebarPart.adopting("Tags", shown: "Folders", visible: ["Library", "Folders"]) == SidebarPart.all)
check("All stays All", SidebarPart.adopting("Tags", shown: SidebarPart.all, visible: all) == SidebarPart.all)
check("a Library row keeps the part", SidebarPart.adopting(nil, shown: "Tags", visible: all) == "Tags")
exit(failures == 0 ? 0 : 1)
