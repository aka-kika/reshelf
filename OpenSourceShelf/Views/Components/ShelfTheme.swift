import AppKit
import SwiftUI

/// The Design Ops colors (Kika, 29 Nov: "the colors round"): the manual's
/// Linen & Ink theme, paper, ink and one soft blue for each look. Everything
/// else is the ink laid over the paper at a low strength, as the Design Ops
/// app does (SwiftShelf-MCP Theme.swift). The asset catalog's AccentColor is
/// the link blue, so the system's switches and picked segments keep white
/// labels readable (review DeepSeek 35). Things that carry a meaning keep their own color
/// (the Top Shelf books, the license warning).
enum ShelfTheme {
    /// Dark or light, and Increase Contrast (review O1: the fixed strengths
    /// stayed weak with it on, where the system colors they replaced grow).
    static func look(_ appearance: NSAppearance) -> (dark: Bool, high: Bool) {
        let match = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua,
                                                .accessibilityHighContrastDarkAqua])
        return (match == .darkAqua || match == .accessibilityHighContrastDarkAqua,
                match == .accessibilityHighContrastAqua || match == .accessibilityHighContrastDarkAqua)
    }

    private static func dynamic(light: UInt32, dark: UInt32, alpha: CGFloat = 1,
                                highContrastAlpha: CGFloat? = nil) -> NSColor {
        NSColor(name: nil) { appearance in
            let l = look(appearance)
            let a = l.high ? (highContrastAlpha ?? alpha) : alpha
            return NSColor(hex: l.dark ? dark : light).withAlphaComponent(a)
        }
    }

    static let paperNS = dynamic(light: 0xF0EEE9, dark: 0x1E1F22)
    /// Top Shelf's sage (Kika, 12 Dec: "green means approved"): her pick in
    /// dark, a deeper one on light paper so the small row icon reads.
    static let topShelfNS = dynamic(light: 0x6F9E78, dark: 0x9CC5A1)
    static let topShelf = Color(nsColor: topShelfNS)
    static let inkNS = dynamic(light: 0x2B2B2E, dark: 0xE6E4DF)
    /// The sidebar: the paper a touch deeper (ink over paper at 0.04).
    static let sideNS = NSColor(name: nil) { appearance in
        let isDark = look(appearance).dark
        let paper = NSColor(hex: isDark ? 0x1E1F22 : 0xF0EEE9)
        let ink = NSColor(hex: isDark ? 0xE6E4DF : 0x2B2B2E)
        return paper.blended(withFraction: 0.04, of: ink) ?? paper
    }

    static let paper = Color(nsColor: paperNS)
    static let side = Color(nsColor: sideNS)
    /// The repo table and its column, top to foot (Kika, 21 Dec: the top and
    /// the foot "fit the database color"): the gray the table had on macOS 27
    /// in dark, white in light. Its shaded rows lay the system's stripe over it.
    static let tableNS = dynamic(light: 0xFFFFFF, dark: 0x282828)

    /// The repo table's shaded row (Kika, 21 Dec: the system's light shade,
    /// #F4F5F5 on white, did not show on her screen); stronger with Increase
    /// Contrast. In dark the system's own, which she sees.
    /// The unshaded row: the table's white in light, the system's in dark.
    static func tableNSOver(_ dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            look(appearance).dark ? dark : NSColor(hex: 0xFFFFFF)
        }
    }

    static func stripeNS(dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            let l = look(appearance)
            if l.dark { return dark }
            return NSColor(hex: l.high ? 0xE4E4E6 : 0xEDEDEE)
        }
    }
    static let table = Color(nsColor: tableNS)
    static let ink = Color(nsColor: inkNS)
    /// Body, row text and column titles: the ink at 0.85, never full white.
    static let text = Color(nsColor: dynamic(light: 0x2B2B2E, dark: 0xE6E4DF, alpha: 0.85, highContrastAlpha: 1))
    /// Quiet text that still has to be read (counts, notes, small labels):
    /// the manual's muted level, 0.74; 5.1 : 1 on the light sidebar.
    static let muted = Color(nsColor: dynamic(light: 0x2B2B2E, dark: 0xE6E4DF, alpha: 0.74, highContrastAlpha: 0.92))
    /// Every divider and hairline (the Design Ops app's line: ink at 0.09).
    static let line = Color(nsColor: dynamic(light: 0x2B2B2E, dark: 0xE6E4DF, alpha: 0.09, highContrastAlpha: 0.3))
    static let accent = Color(nsColor: dynamic(light: 0x7FA8C9, dark: 0x9CC1DC))
    /// Text in the accent, readable on the paper: links.
    static let link = Color(nsColor: dynamic(light: 0x3A6A91, dark: 0x9CC1DC))
    /// The selected sidebar row's label: the link blue, a step darker in
    /// light so it reads on the row's tint (5.4 : 1; the link was 4.1).
    static let selectedLabel = Color(nsColor: dynamic(light: 0x2F5878, dark: 0x9CC1DC))
    /// The selected list row: the accent strong enough to be seen (light
    /// 0.26, dark 0.20; at 0.12 it was 1.09 : 1 against the paper).
    static let selection = Color(nsColor: NSColor(name: nil) { appearance in
        let l = look(appearance)
        return NSColor(hex: l.dark ? 0x9CC1DC : 0x7FA8C9).withAlphaComponent(l.high ? 0.4 : (l.dark ? 0.20 : 0.26))
    })
    /// The tint of a text box (`.tint`): the system makes the selected text's
    /// color and the cursor from it. Without one they follow the Mac's accent,
    /// and Graphite's is #DDDDDD in light: the note box's own shade, so a
    /// selection could not be seen (Kika, 31 Dec: "feels like its not
    /// selecting"). One value for both looks, a stronger blue than `link`: the
    /// system pales it a lot (#C1D8ED in light, #4D6479 in dark).
    static let textBoxTint = Color(nsColor: NSColor(hex: 0x2F7CC4))
    /// The header icons: dim at rest, brighter under the pointer (manual
    /// 0.46 / 0.72), stronger with Increase Contrast.
    static func iconAlpha(hovering: Bool, high: Bool) -> Double {
        high ? (hovering ? 1 : 0.8) : (hovering ? 0.72 : 0.46)
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension View {
    /// The main button of a sheet, in reshelf's button blue. Without the tint
    /// macOS 27 draws it in the system's bright blue in light mode (31 Dec).
    func mainButton() -> some View {
        buttonStyle(.borderedProminent).tint(Color("AccentColor"))
    }
}
