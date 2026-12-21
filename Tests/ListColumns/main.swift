import Foundation

var failures = 0
func check(_ name: String, _ ok: Bool) {
    print((ok ? "PASS: " : "FAIL: ") + name)
    if !ok { failures += 1 }
}

let all = ListColumn.allCases
check("the default shows every column in order", ListColumnLayout().visible == all)
check("the default is the default", ListColumnLayout().isDefault)

let hidden = ListColumnLayout(order: ListColumnLayout.columns, hidden: ["Language", "Stars"])
check("hidden columns leave the table", hidden.visible == [.name, .shelf, .category, .license, .updated, .cloned])
check("Name cannot be hidden", ListColumnLayout(order: ListColumnLayout.columns, hidden: ["Name"]).visible.first == .name)

let moved = ListColumnLayout(order: ["Stars", "Name"], hidden: [])
check("her order first, missing columns after in their default place",
      moved.visible == [.stars, .name, .shelf, .category, .language, .license, .updated, .cloned])
check("unknown names and repeats are dropped",
      ListColumnLayout(order: ["Name", "Tags", "Name"], hidden: ["Tags"]).normalized == ListColumnLayout())

// Stored and read back through UserDefaults, as Settings and the table do.
let suite = "reshelf.tests.listcolumns.\(UUID().uuidString)"
let defaults = UserDefaults(suiteName: suite)!
ListColumnLayout(order: ["License", "Name"], hidden: ["Cloned"]).save(defaults)
let read = ListColumnLayout.current(defaults)
check("saved and read back", read.visible.first == .license && !read.visible.contains(.cloned))
ListColumnLayout().save(defaults)
check("Reset removes the key", defaults.string(forKey: ListColumnLayout.storageKey) == nil)
check("an empty or broken value reads as the default",
      ListColumnLayout.decode("").isDefault && ListColumnLayout.decode("{nope").isDefault)
defaults.removePersistentDomain(forName: suite)

if failures > 0 { print("\(failures) failed"); exit(1) }
print("ListColumns: all passed")
