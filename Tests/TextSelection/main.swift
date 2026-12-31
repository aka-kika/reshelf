import AppKit
import SwiftUI

var failures = 0
func check(_ name: String, _ ok: Bool) {
    print(ok ? "ok   \(name)" : "FAIL \(name)")
    if !ok { failures += 1 }
}

func linear(_ v: CGFloat) -> Double {
    v <= 0.04045 ? Double(v) / 12.92 : pow((Double(v) + 0.055) / 1.055, 2.4)
}
func luminance(_ c: NSColor) -> Double {
    0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
}
func contrast(_ a: NSColor, _ b: NSColor) -> Double {
    let (x, y) = (luminance(a), luminance(b))
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)
}
/// How far apart two colors look (CIE Lab): a pale blue on a warm gray of the
/// same lightness shows, which contrast alone does not see. 10 is easy to see;
/// Graphite's gray on the note box is about 3.
func distance(_ a: NSColor, _ b: NSColor) -> Double {
    func lab(_ c: NSColor) -> [Double] {
        let r = linear(c.redComponent), g = linear(c.greenComponent), b = linear(c.blueComponent)
        func f(_ t: Double) -> Double { t > 0.008856 ? cbrt(t) : 7.787 * t + 16.0 / 116 }
        let x = f((0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047)
        let y = f(0.2126 * r + 0.7152 * g + 0.0722 * b)
        let z = f((0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883)
        return [116 * y - 16, 500 * (x - y), 200 * (y - z)]
    }
    return zip(lab(a), lab(b)).map { ($0 - $1) * ($0 - $1) }.reduce(0, +).squareRoot()
}
/// `top` at `strength` over `under`, both read in the current look.
func over(_ top: NSColor, _ strength: CGFloat, _ under: NSColor) -> NSColor {
    under.usingColorSpace(.sRGB)!.blended(withFraction: strength, of: top.usingColorSpace(.sRGB)!)!
}

struct Boxes: View {
    @State private var text = "select me"
    var body: some View {
        VStack {
            TextEditor(text: $text).tint(ShelfTheme.textBoxTint)
            TextField("", text: $text).tint(ShelfTheme.textBoxTint)
        }
    }
}

@MainActor func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
    (view as? T) ?? view.subviews.lazy.compactMap { find(type, in: $0) }.first
}

MainActor.assumeIsolated {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    let host = NSHostingView(rootView: Boxes())
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 120), styleMask: [.titled],
                          backing: .buffered, defer: true)
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.2))

    let editor = find(NSTextView.self, in: host)
    let field = find(NSTextField.self, in: host)
    if let field { window.makeFirstResponder(field) }
    let boxes = [("the note box", editor), ("a text field", field?.currentEditor() as? NSTextView)]

    for (look, name) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
        NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
            // Ink at 0.04 over the details panel's shade.
            let paper = over(ShelfTheme.inkNS, 0.04, ShelfTheme.sideNS)
            for (box, view) in boxes {
                let selected = (view?.selectedTextAttributes[.backgroundColor] as? NSColor)?.usingColorSpace(.sRGB)
                guard let selected else { check("\(look): \(box) has a selection color", false); continue }
                print(String(format: "     distance %.0f, words on it %.1f : 1",
                             distance(selected, paper), contrast(ShelfTheme.inkNS.usingColorSpace(.sRGB)!, selected)))
                check("\(look): a selection shows in \(box)", distance(selected, paper) >= 10)
                check("\(look): the words on it read in \(box)",
                      contrast(ShelfTheme.inkNS.usingColorSpace(.sRGB)!, selected) >= 4.5)
            }
        }
    }
}
exit(failures == 0 ? 0 : 1)
