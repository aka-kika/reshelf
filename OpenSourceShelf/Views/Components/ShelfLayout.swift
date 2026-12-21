import AppKit
import SwiftUI

enum ShelfLayout {
    /// Shared height of every column's top row, so the dividers align. The row
    /// is the window's title bar: an empty unified toolbar makes it 52 pt and
    /// lets macOS place the traffic lights at 26, 26 (Design Ops, Traffic
    /// lights; Kika's pick, 29 Nov).
    static let splitColumnHeaderHeight: CGFloat = 52
    static let splitColumnHeaderHorizontalPadding: CGFloat = 16
    /// The foot under the list and under the inspector: one height, so both
    /// feet's hairlines sit on one line.
    static let columnFootHeight: CGFloat = 32
    /// How far the sidebar's first heading drops so it shares the
    /// inspector's first heading line.
    static let sidebarHeadingDrop: CGFloat = 17
    /// Extra leading inset for a header that sits at the window's top-left:
    /// it clears the traffic lights, the sidebar button and the search button
    /// beside them (its right edge at 152.5), so content starts at 162.
    static let trafficLightHeaderInset: CGFloat = 146
    /// The window's own sidebar and inspector buttons (Design Ops, Sidebar
    /// and Inspector): on the traffic lights' line, the sidebar button 38.5
    /// after the green light, the inspector button 26 from the right edge.
    /// They stay put when a panel closes.
    static let sidebarToggleCenter = CGPoint(x: 110.5, y: 26)
    /// Search, beside the sidebar button (Kika, 21 Dec: it moved there from
    /// the list's title row).
    static let searchButtonCenter = CGPoint(x: 140.5, y: 26)
    static let inspectorToggleFromRight: CGFloat = 26
    /// Room a column's top row leaves at its right end for the inspector button.
    static let inspectorToggleRoom: CGFloat = 28

    static let sidebarWidth = (min: 200.0, ideal: 220.0, max: 320.0)
    /// Sidebar rows (Design Ops, Icons and Spacing and type): one icon size and
    /// weight, one text size, for every row kind.
    static let rowIconSize: CGFloat = 14.5
    static let rowTextSize: CGFloat = 12.5
    static let inspectorWidth = (min: 280.0, ideal: 320.0, max: 420.0)
}

extension View {
    /// macOS 26+ draws a "scroll pocket" glass band over the title-bar region of
    /// each split column. Our column headers ARE the title bar, so that band just
    /// paints a gray/dark overlay on top of them — hide it where available.
    @ViewBuilder
    func hidesTopScrollEdgeEffect() -> some View {
        if #available(macOS 26.0, *) {
            scrollEdgeEffectHidden(true, for: .top)
        } else {
            self
        }
    }
}

/// One look for every icon in the merged title-bar/header row (Design Ops,
/// Icons: 13.5 light, the ink at 0.46, 0.72 under the pointer, no frame).
/// Kika, 29 Nov: "make icons same color, the dimmed ones are the good ones".
struct HeaderIconImage: View {
    let systemImage: String
    var isHovering = false
    @Environment(\.colorSchemeContrast) private var contrast

    static let size: CGFloat = 13.5
    static let rest = 0.46
    static let hover = 0.72

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: Self.size, weight: .light))
            .foregroundStyle(ShelfTheme.ink.opacity(ShelfTheme.iconAlpha(hovering: isHovering,
                                                                         high: contrast == .increased)))
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
    }
}

/// A menu button's label is drawn by AppKit in the full text color, which
/// made Language and Sort brighter than Search and the panel button. Their
/// icon is this ready-colored image instead: drawn at paint time, so the
/// color follows light and dark.
struct HeaderMenuIconImage: View {
    let systemImage: String
    var isHovering = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        // The look is part of the image's key, so a switch between light and
        // dark redraws it at once (review O4: a cached image kept the old ink).
        Image(nsImage: Self.image(systemImage,
                                  alpha: ShelfTheme.iconAlpha(hovering: isHovering, high: contrast == .increased),
                                  dark: scheme == .dark))
            // The same 24 pt target as the other header icons (DeepSeek 25).
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
    }

    private static var cache: [String: NSImage] = [:]

    static func image(_ symbol: String, alpha: Double, dark: Bool? = nil) -> NSImage {
        let key = "\(symbol)-\(alpha)-\(dark.map { $0 ? "dark" : "light" } ?? "any")"
        if let hit = cache[key] { return hit }
        let config = NSImage.SymbolConfiguration(pointSize: HeaderIconImage.size, weight: .light)
        guard let base = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return NSImage() }
        // Paint the symbol solid in the ink, then fade the whole of it. A
        // see-through color painted over the black symbol stayed near black
        // on a light window (build 50, light mode: two icons darker).
        let image = NSImage(size: base.size, flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.setAlpha(alpha)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            base.draw(in: rect)
            (dark.map { NSColor(hex: $0 ? 0xE6E4DF : 0x2B2B2E) } ?? ShelfTheme.inkNS).set()
            rect.fill(using: .sourceAtop)
            context.endTransparencyLayer()
            return true
        }
        image.isTemplate = false
        cache[key] = image
        return image
    }
}

extension View {
    /// Color only on hover: quick in, slower out (Design Ops, Hover).
    func headerIconHover(_ isHovering: Binding<Bool>) -> some View {
        onHover { inside in
            withAnimation(.easeOut(duration: inside ? 0.12 : 0.22)) {
                isHovering.wrappedValue = inside
            }
        }
    }
}

/// Icon button used in the merged title-bar/header row.
struct HeaderChromeButton: View {
    let systemImage: String
    var help: String = ""
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HeaderIconImage(systemImage: systemImage, isHovering: isHovering)
        }
        .buttonStyle(.plain)
        .headerIconHover($isHovering)
        .help(help)
        .accessibilityLabel(help)
        .titlebarClickable(action: action)
    }
}

struct AlignedSplitColumnHeader<Content: View>: View {
    /// Extra leading inset (used by the sidebar column to clear the traffic lights).
    var leadingInset: CGFloat = 0
    /// Extra trailing inset (room for the window's inspector button).
    var trailingInset: CGFloat = 0
    /// The column's own side inset, so the top row shares the body's edges
    /// (the inspector's body uses 20, Design Ops inspector.side).
    var sideInset: CGFloat = ShelfLayout.splitColumnHeaderHorizontalPadding
    /// The sidebar's top row has no line under it (as in Design Ops).
    var showsLine = true
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: ShelfLayout.splitColumnHeaderHeight)
                .padding(.leading, sideInset + leadingInset)
                .padding(.trailing, sideInset + trailingInset)

            // The fine hairline under the header row — aligned across all three
            // columns because each column lays out from the window's top edge.
            // Drawn, not Divider(): on the sidebar's material a Divider all but
            // vanished in light mode. Open: on the column's content edges.
            ColumnHairline(inset: sideInset)
                .opacity(showsLine ? 1 : 0)
        }
    }
}

extension View {
    /// The sidebar's own shade behind its column, on every system.
    @ViewBuilder func sidebarShade() -> some View {
        self.background(ShelfTheme.side.ignoresSafeArea())
    }
}

/// Scroll bars stay hidden unless Settings > General > Show scroll bars is on
/// (Design Ops, Scroll bars; Kika, 29 Nov: "hide scroll in side bar also").
enum ScrollBars {
    static let storageKey = "reshelf.showScrollBars"
}

private struct QuietScrollBars: ViewModifier {
    @AppStorage(ScrollBars.storageKey) private var showScrollBars = false

    func body(content: Content) -> some View {
        // .never, not .hidden: macOS still shows .hidden bars when the system
        // is set to always show them (a mouse, no trackpad).
        content.scrollIndicators(showScrollBars ? .automatic : .never)
    }
}

extension View {
    func quietScrollBars() -> some View { modifier(QuietScrollBars()) }
}

/// One hairline for column tops and feet: the separator color, 1 pt, the
/// same on the sidebar's material as on the plain columns.
struct ColumnHairline: View {
    /// Open, as the Design Ops lines: it starts and stops on the edges the
    /// column's content keeps, never side to side (29 Nov).
    var inset: CGFloat = 0

    var body: some View {
        Rectangle()
            .fill(ShelfTheme.line)
            .frame(height: 1)
            .padding(.horizontal, inset)
            .accessibilityHidden(true)
    }
}

/// The foot every column ends with (Design Ops: the columns end together):
/// a hairline, then a row of `columnFootHeight`. Empty is fine.
struct ColumnFoot<Content: View>: View {
    var sideInset: CGFloat = ShelfLayout.splitColumnHeaderHorizontalPadding
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            ColumnHairline(inset: sideInset)
            HStack(spacing: 12) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, sideInset)
                .frame(height: ShelfLayout.columnFootHeight)
        }
    }
}
