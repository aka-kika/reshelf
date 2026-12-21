import Foundation

/// The repo table's columns (Kika, 21 Dec: "option for the columns layout and
/// show hide toggle like the side bar and inspector").
enum ListColumn: String, CaseIterable {
    case name = "Name"
    case shelf = "Shelf"
    case category = "Category"
    case language = "Language"
    case stars = "Stars"
    case license = "License"
    case updated = "Updated"
    case cloned = "Cloned"

    var title: String { rawValue }

    /// Its icon in Settings > Layout.
    var icon: String {
        switch self {
        case .name: "textformat"
        case .shelf: ProjectStatus.topShelf.sfSymbol
        case .category: "square.stack.3d.up"
        case .language: "chevron.left.forwardslash.chevron.right"
        case .stars: "number"
        case .license: "doc.text"
        case .updated: "calendar"
        case .cloned: "laptopcomputer.and.arrow.down"
        }
    }

    /// Its width in the table: the least, where it starts, and the most.
    var width: (min: CGFloat, ideal: CGFloat, max: CGFloat?) {
        switch self {
        case .name: (140, 150, nil)
        case .shelf: (34, 36, 48)
        case .category: (70, 86, nil)
        case .language: (56, 70, nil)
        // Room for the sort arrow beside the title.
        case .stars: (50, 60, nil)
        case .license: (60, 80, nil)
        case .updated: (66, 78, nil)
        case .cloned: (30, 34, 44)
        }
    }
}

/// The columns in her order and the ones she hid, kept in UserDefaults like
/// the sidebar's sections (`SidebarLayout`). Name can move, not hide.
struct ListColumnLayout: Codable, Equatable {
    static let columns = ListColumn.allCases.map(\.rawValue)
    static let alwaysShown: Set<String> = [ListColumn.name.rawValue]
    static let storageKey = "reshelf.list.columns"

    var order: [String] = columns
    var hidden: [String] = []

    /// Unknown names out, missing ones appended in their default place.
    var normalized: ListColumnLayout {
        var seen = Set<String>()
        var out = order.filter { Self.columns.contains($0) && seen.insert($0).inserted }
        for name in Self.columns where !out.contains(name) { out.append(name) }
        let hide = Set(hidden).intersection(Self.columns).subtracting(Self.alwaysShown)
        return ListColumnLayout(order: out, hidden: Self.columns.filter { hide.contains($0) })
    }

    /// What the table shows, in order.
    var visible: [ListColumn] {
        let n = normalized
        return n.order.filter { !n.hidden.contains($0) }.compactMap(ListColumn.init(rawValue:))
    }

    var isDefault: Bool { normalized == ListColumnLayout() }

    /// From the stored text (what `@AppStorage` holds); the default when empty or unreadable.
    static func decode(_ json: String) -> ListColumnLayout {
        guard !json.isEmpty,
              let layout = try? JSONDecoder().decode(ListColumnLayout.self, from: Data(json.utf8))
        else { return ListColumnLayout() }
        return layout.normalized
    }

    static func current(_ defaults: UserDefaults = .standard) -> ListColumnLayout {
        decode(defaults.string(forKey: storageKey) ?? "")
    }

    /// Saves it; the default removes the key (Reset).
    func save(_ defaults: UserDefaults = .standard) {
        let n = normalized
        if n.isDefault {
            defaults.removeObject(forKey: Self.storageKey)
        } else if let data = try? JSONEncoder().encode(n), let json = String(data: data, encoding: .utf8) {
            defaults.set(json, forKey: Self.storageKey)
        }
    }
}
