import AppKit
import SwiftUI

/// The owl's face in one color (round 3, Kika: "reshelf mon icon"), for the
/// Reshelfed row and marks. A template image, so it takes the text color
/// like an SF Symbol. Made from AppIcon.png: the face without the ring.
enum ReshelfOwlGlyph {
    static let nsImage: NSImage? = {
        guard let url = Bundle.main.url(forResource: "ReshelfOwlGlyph", withExtension: "png"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.isTemplate = true
        return image
    }()
}

/// The one-color owl as a view; it takes the foreground style like a symbol.
struct ReshelfOwlMark: View {
    var size: CGFloat = 13

    var body: some View {
        if let image = ReshelfOwlGlyph.nsImage {
            Image(nsImage: image)
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            Image(systemName: "checkmark.seal")
                .font(.system(size: size * 0.85))
        }
    }
}

/// The Git logomark in one color, the All Repos row's icon (Kika, 12 Dec).
/// The official black logomark from git-scm.com/community/logos, unchanged,
/// as a template asset so it takes the row's color like a symbol. Git Logo
/// by Jason Long, CC BY 3.0 (ACKNOWLEDGEMENTS.md). Only a row icon: never
/// a logo for reshelf.
struct GitLogomarkIcon: View {
    static let assetName = SidebarItem.gitLogomarkAsset
    var size: CGFloat = 13

    var body: some View {
        Image(Self.assetName)
            .renderingMode(.template)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .accessibilityLabel("All Repos")
    }
}

/// The Collector's jar of finds, drawn for reshelf (Kika, 31 Dec): a template
/// asset, so it takes the row's color like a symbol. `size` is the point size
/// of the SF Symbols beside it; the jar is drawn a little larger than that
/// number, to stand as tall as they do.
struct FindsJarIcon: View {
    static let scale: CGFloat = 1.16
    var size: CGFloat = 13

    var body: some View {
        Image(ProjectStatus.findsJarAsset)
            .renderingMode(.template)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size * Self.scale, height: size * Self.scale)
            .accessibilityHidden(true)
    }
}

/// The UI mark's look, shared by the list row, the menu and the inspector
/// (Kika picked the brush, 11 Nov).
enum ReshelfMarks {
    static let uiSymbol = "paintbrush.pointed"
    /// "Why I Saved This" holds a note: the list row and the folded section
    /// (Design Ops: symbol.notes).
    static let noteSymbol = "text.menu"
    /// A quiet lavender, like the sidebar's shelf tints.
    static let uiTint = Color(red: 0.61, green: 0.56, blue: 0.82)
}

/// A menu icon in its own color. Menus draw SF Symbols as templates (one
/// color), so the shelf colors are baked into a non-template image.
enum MenuIcon {
    private static var cache: [String: NSImage] = [:]

    static func image(_ symbol: String, color: NSColor?) -> NSImage {
        let key = symbol + (color.map { "\($0)" } ?? "-")
        if let hit = cache[key] { return hit }
        if symbol == ProjectStatus.findsJarAsset {
            // Our own drawing: sized as the symbols beside it, the menu's color.
            let side = 13 * FindsJarIcon.scale
            let jar = (NSImage(named: symbol)?.copy() as? NSImage) ?? NSImage()
            jar.size = NSSize(width: side, height: side)
            jar.isTemplate = true
            cache[key] = jar
            return jar
        }
        var config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        if let color { config = config.applying(.init(paletteColors: [color])) }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) ?? NSImage()
        image.isTemplate = color == nil
        cache[key] = image
        return image
    }
}

extension ProjectStatus {
    /// The sidebar's tint for this shelf (The Collector has none: plain).
    var menuTint: NSColor? {
        switch self {
        case .topShelf: ShelfTheme.topShelfNS
        case .collector: nil
        case .yardSale: NSColor(red: 0.86, green: 0.58, blue: 0.50, alpha: 1)
        }
    }
}
