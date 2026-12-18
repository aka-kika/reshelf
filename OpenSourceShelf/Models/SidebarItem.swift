import Foundation

enum SidebarItem: String, Identifiable, CaseIterable {
    // Library (shelf state)
    case allProjects = "allProjects"
    case topShelf = "topShelf"
    case collector = "collector"
    case yardSale = "yardSale"
    case cloned = "cloned"
    /// Repos whose code went into one of her projects (`ToolProject.usedIn`).
    /// Kika, 11 Nov: "reshelfed", with the owl in one color.
    case reshelfed = "reshelfed"

    // Categories
    case databaseTools = "databaseTools"
    case backendTools = "backendTools"
    case agentTools = "agentTools"
    case computerUseTools = "computerUseTools"
    case mcpTools = "mcpTools"
    case internalTools = "internalTools"
    case workspaceTools = "workspaceTools"
    case knowledgeTools = "knowledgeTools"
    case macOSTools = "macOSTools"
    case swiftUITools = "swiftUITools"
    case cliTools = "cliTools"
    case editorTools = "editorTools"
    case devopsTools = "devopsTools"
    case automationTools = "automationTools"
    case mediaTools = "mediaTools"
    case securityTools = "securityTools"
    case utilityTools = "utilityTools"
    case frontendTools = "frontendTools"
    case gamesTools = "gamesTools"
    case localFirst = "localFirst"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .allProjects: "All Repos"
        case .topShelf: "Top Shelf"
        case .collector: "The Collector"
        case .yardSale: "Yard Sale"
        case .cloned: "Cloned"
        case .reshelfed: "Reshelfed"
        case .databaseTools: "Database"
        case .backendTools: "Backend"
        case .agentTools: "AI / Agent"
        case .computerUseTools: "Computer Use"
        case .mcpTools: "MCP"
        case .internalTools: "Internal Tools"
        case .workspaceTools: "Workspace"
        case .knowledgeTools: "Knowledge"
        case .macOSTools: "macOS"
        case .swiftUITools: "SwiftUI"
        case .cliTools: "CLI"
        case .editorTools: "Editor"
        case .devopsTools: "DevOps"
        case .automationTools: "Automation"
        case .mediaTools: "Media"
        case .securityTools: "Security"
        case .utilityTools: "Utility"
        case .frontendTools: "Frontend"
        case .gamesTools: "Games"
        case .localFirst: "Local-First"
        }
    }

    /// The Git logomark asset (the All Repos row; `GitLogomarkIcon` draws it).
    static let gitLogomarkAsset = "GitLogomark"
    /// A copy on this Mac: the sidebar row, the list row and the inspector
    /// (Kika, 18 Dec; it was a drive).
    static let clonedSymbol = "laptopcomputer.and.arrow.down"

    var icon: String {
        switch self {
        // The row draws the Git logomark instead (`GitLogomarkIcon`).
        case .allProjects: SidebarItem.gitLogomarkAsset
        case .topShelf: ProjectStatus.topShelf.sfSymbol
        case .collector: ProjectStatus.collector.sfSymbol
        case .yardSale: ProjectStatus.yardSale.sfSymbol
        case .cloned: SidebarItem.clonedSymbol
        // The row draws the owl glyph instead (`ReshelfOwlGlyph`).
        case .reshelfed: "checkmark.seal"
        case .databaseTools: "cylinder"
        case .backendTools: "server.rack"
        case .agentTools: "brain"
        case .computerUseTools: "cursorarrow.click.2"
        case .mcpTools: "puzzlepiece.extension"
        case .internalTools: "rectangle.grid.2x2"
        case .workspaceTools: "rectangle.3.group"
        case .knowledgeTools: "book"
        case .macOSTools: "macbook"
        case .swiftUITools: "swift"
        case .cliTools: "terminal"
        case .editorTools: "doc.text"
        case .devopsTools: "gearshape.2"
        case .automationTools: "arrow.triangle.2.circlepath"
        case .mediaTools: "photo.on.rectangle"
        case .securityTools: "lock.shield"
        case .utilityTools: "wrench.and.screwdriver"
        case .frontendTools: "globe"
        case .gamesTools: "gamecontroller"
        case .localFirst: "house"
        }
    }

    /// Top category filters shown in the sidebar (full taxonomy stays in CategoryClassifier).
    static let sidebarCategoryItems: [SidebarItem] = [
        .databaseTools, .backendTools, .agentTools,
        .computerUseTools, .mcpTools, .internalTools,
        .workspaceTools, .knowledgeTools, .macOSTools, .swiftUITools, .cliTools, .editorTools,
        .devopsTools, .automationTools, .mediaTools,
        .securityTools, .utilityTools, .frontendTools, .gamesTools, .localFirst,
    ]

    /// Items shown in the sidebar list (catalog filters only).
    static var sidebarCatalogItems: [SidebarItem] {
        [.allProjects, .topShelf, .collector, .yardSale, .cloned, .reshelfed] + sidebarCategoryItems
    }

    /// Sidebar items that narrow the catalog list.
    var isCatalogFilter: Bool {
        switch self {
        case .allProjects:
            return false
        default:
            return true
        }
    }

    /// Whether a catalog row matches this sidebar filter (shared by list filtering and counts).
    func matchesCatalogFilter(_ project: ToolProject) -> Bool {
        switch self {
        case .allProjects:
            return true
        case .topShelf:
            return project.statusRaw == ProjectStatus.topShelf.rawValue
        case .collector:
            return project.statusRaw == ProjectStatus.collector.rawValue
        case .yardSale:
            return project.statusRaw == ProjectStatus.yardSale.rawValue
        case .cloned:
            return CatalogCloneService.isCloned(project)
        case .reshelfed:
            return project.isUsed
        case .localFirst:
            return project.isLocalFirst
        default:
            return matchesCategory(project.category)
        }
    }

    /// Whether one category string belongs to this category filter.
    /// The whole name: a custom category Client is not CLI, and Multimedia is not Media.
    /// The count of every sidebar list item, in one pass over the repos: the
    /// same numbers as filtering the repos once per item (review C, M3 D-P6:
    /// 26 passes on every sidebar redraw). A category is looked up by its
    /// lower-cased title; one that is not a sidebar title is tried against
    /// each item as before.
    static func catalogCounts(_ projects: [ToolProject]) -> [SidebarItem: Int] {
        var counts: [SidebarItem: Int] = [:]
        var byTitle: [String: SidebarItem] = [:]
        for item in sidebarCategoryItems {
            if let title = item.categoryTitle { byTitle[title.lowercased()] = item }
        }
        let status: [String: SidebarItem] = [
            ProjectStatus.topShelf.rawValue: .topShelf,
            ProjectStatus.collector.rawValue: .collector,
            ProjectStatus.yardSale.rawValue: .yardSale,
        ]
        for project in projects {
            counts[.allProjects, default: 0] += 1
            if let shelf = status[project.statusRaw] { counts[shelf, default: 0] += 1 }
            if project.isUsed { counts[.reshelfed, default: 0] += 1 }
            if project.isLocalFirst { counts[.localFirst, default: 0] += 1 }
            if CatalogCloneService.isCloned(project) { counts[.cloned, default: 0] += 1 }
            if let item = byTitle[project.category.lowercased()] {
                counts[item, default: 0] += 1
            } else {
                for item in sidebarCategoryItems where item != .localFirst && item.matchesCategory(project.category) {
                    counts[item, default: 0] += 1
                }
            }
        }
        return counts
    }

    func matchesCategory(_ category: String) -> Bool {
        guard let title = categoryTitle else { return false }
        return category.compare(title, options: .caseInsensitive) == .orderedSame
    }

    private var categoryTitle: String? {
        switch self {
        case .databaseTools: "Database"
        case .backendTools: "Backend"
        case .agentTools: "AI / Agent"
        case .computerUseTools: "Computer Use"
        case .mcpTools: "MCP"
        case .internalTools: "Internal Tools"
        case .workspaceTools: "Workspace"
        case .knowledgeTools: "Knowledge"
        case .macOSTools: "macOS"
        case .swiftUITools: "SwiftUI"
        case .cliTools: "CLI"
        case .editorTools: "Editor"
        case .devopsTools: "DevOps"
        case .automationTools: "Automation"
        case .mediaTools: "Media"
        case .securityTools: "Security"
        case .utilityTools: "Utility"
        case .frontendTools: "Frontend"
        case .gamesTools: "Games"
        default: nil
        }
    }

    /// Category names a project can be filed under (the category filters,
    /// minus the Local-First flag, which isn't a category).
    static var assignableCategoryTitles: [String] {
        sidebarCategoryItems.filter { $0 != .localFirst }.map(\.title)
    }
}

/// The sidebar's tag identity. "menu-bar" and "menubar" share a key.
/// "+" and "#" stay, so C, C++ and C# stay three tags.
/// The newest repos by date added, ties in list order: what
/// `sorted { $0.addedDate > $1.addedDate }.prefix(count)` gave, with each date
/// read once instead of inside the sort (review C, F8: the sidebar's Recent
/// tags sorted the whole shelf on every redraw).
enum NewestRepos {
    static func prefix(_ projects: [ToolProject], _ count: Int) -> [ToolProject] {
        let dates = projects.map(\.addedDate)
        let order = projects.indices.sorted { a, b in
            dates[a] != dates[b] ? dates[a] > dates[b] : a < b
        }
        return order.prefix(count).map { projects[$0] }
    }
}

enum SidebarTagKey {
    static func key(for tag: String) -> String {
        String(tag.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "+" || $0 == "#" })
    }
}

enum SidebarSection: String {
    case library = "Library"
    case myRepos = "My Repos"
    case folders = "Folders"
    case categories = "Categories"
    case tags = "Tags"
}
