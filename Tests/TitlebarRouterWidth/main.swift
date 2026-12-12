import AppKit

// The title-bar click band must stay as wide as the window, or the sidebar
// button on the left gets no clicks once the window grows (card 0e60).
var failures = 0
func check(_ name: String, _ ok: Bool) {
    print((ok ? "PASS: " : "FAIL: ") + name)
    if !ok { failures += 1 }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 900, height: 450),
                      styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                      backing: .buffered, defer: false)
ShelfWindowChrome.installTitlebarClickRouter(in: window)
func router() -> NSView? {
    window.titlebarAccessoryViewControllers.first { $0.view is TitlebarClickRouterView }?.view
}
check("the band is installed", router() != nil)
window.setFrame(NSRect(x: -4000, y: -4000, width: 1400, height: 760), display: false)
RunLoop.main.run(until: Date().addingTimeInterval(0.8))
let band = router()?.frame.width ?? 0
check("after the window grows the band is as wide as the window (\(band) vs 1400)", abs(band - 1400) < 1)
exit(failures == 0 ? 0 : 1)
