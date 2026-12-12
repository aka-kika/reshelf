/// The sidebar's lower part, picked in its foot (Kika's pick B, 29 Nov):
/// All, or one of My Repos, Folders, Categories, Tags. Library is always on top.
enum SidebarPart {
    static let storageKey = "reshelf.sidebar.shownPart"
    static let all = "All"

    /// The sections to list: everything in the Layout order (All), or
    /// Library on top and then the one part. A part hidden in Settings >
    /// Layout falls back to All.
    static func sections(_ visible: [String], showing shown: String) -> [String] {
        guard shown != all, visible.contains(shown) else { return visible }
        return (visible.contains("Library") ? ["Library"] : []) + [shown]
    }

    /// The part to show after a row was picked in `part` while `shown` is
    /// shown. A part hidden in Settings > Layout is not stored (the sidebar
    /// shows All then), so showing that section again later does not narrow
    /// the sidebar on its own (review C, M27).
    static func adopting(_ part: String?, shown: String, visible: [String]) -> String {
        guard let part, shown != all, part != shown else { return shown }
        return visible.contains(part) ? part : all
    }

    /// The part a selection belongs to; nil for Library's rows.
    static func part(of selection: ShelfSelection?) -> String? {
        switch selection {
        case .tag?: return "Tags"
        case .myRepo?: return "My Repos"
        case .folder?: return "Folders"
        case .builtin(let item)?:
            return SidebarItem.sidebarCategoryItems.contains(item) ? "Categories" : nil
        case nil: return nil
        }
    }
}
