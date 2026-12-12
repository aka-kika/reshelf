import AppKit

var failures = 0
func check(_ name: String, _ ok: Bool) { print((ok ? "PASS: " : "FAIL: ") + name); if !ok { failures += 1 } }

/// The strongest pixel of the icon drawn on white (light) or on the dark paper.
func strongest(_ appearance: NSAppearance.Name, on background: NSColor) -> (alpha: CGFloat, contrast: CGFloat) {
    let image = HeaderMenuIconImage.image("arrow.up.arrow.down", alpha: HeaderIconImage.rest)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 60, pixelsHigh: 60, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    var result: (CGFloat, CGFloat) = (0, 0)
    NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        background.usingColorSpace(.deviceRGB)!.setFill()
        NSRect(x: 0, y: 0, width: 60, height: 60).fill()
        image.draw(in: NSRect(x: 10, y: 10, width: 40, height: 40))
        NSGraphicsContext.restoreGraphicsState()
        let bg = background.usingColorSpace(.deviceRGB)!.brightnessComponent
        var most: CGFloat = 0
        for x in 0..<60 { for y in 0..<60 {
            let c = rep.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!
            most = max(most, abs(c.brightnessComponent - bg))
        } }
        result = (HeaderIconImage.rest, most)
    }
    return result
}

let light = strongest(.aqua, on: NSColor(srgbRed: 0.94, green: 0.93, blue: 0.91, alpha: 1))
let dark = strongest(.darkAqua, on: NSColor(srgbRed: 0.12, green: 0.12, blue: 0.13, alpha: 1))
// The ink at 0.46 over the paper differs from it by about half the ink's own contrast.
check("light: the menu icon is dim, not near black (contrast \(light.contrast))", light.contrast > 0.2 && light.contrast < 0.5)
check("dark: the menu icon is dim (contrast \(dark.contrast))", dark.contrast > 0.2 && dark.contrast < 0.5)
exit(failures == 0 ? 0 : 1)
