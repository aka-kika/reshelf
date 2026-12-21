import SwiftUI

struct ProjectIcon: View {
    let project: ToolProject
    var size: CGFloat = 28

    var body: some View {
        RepoIcon(id: project.id, data: project.iconData, size: size)
    }
}

/// A repo's icon from its id and image data, without the model: the repo
/// table draws from plain row copies (`RepoRow`).
struct RepoIcon: View {
    let id: UUID
    let data: Data?
    var size: CGFloat = 28

    var body: some View {
        if let data, let nsImage = ProjectIconCache.image(id: id, data: data, size: size) {
            Image(nsImage: nsImage)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.2))
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.18)
                    .fill(Color.blue.opacity(0.08))
                    .frame(width: size, height: size)
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: size * 0.45))
                    .foregroundStyle(.secondary.opacity(0.5))
            }
        }
    }
}

/// Icons decoded once, as small as they are drawn (Kika, 21 Dec: scrolling
/// the table felt slow; every row decoded its full-size icon again). Keyed
/// by repo and size; a hit needs the same bytes, so a new icon of the same
/// length (a new owner's avatar) is decoded again (review, 21 Dec).
enum ProjectIconCache {
    private final class Entry {
        let data: Data
        let image: NSImage
        init(data: Data, image: NSImage) {
            self.data = data
            self.image = image
        }
    }

    private static let cache: NSCache<NSString, Entry> = {
        let cache = NSCache<NSString, Entry>()
        cache.countLimit = 4000
        return cache
    }()

    static func image(id: UUID, data: Data, size: CGFloat) -> NSImage? {
        let key = "\(id.uuidString)|\(Int(size))" as NSString
        if let hit = cache.object(forKey: key), hit.data == data { return hit.image }
        guard let full = NSImage(data: data) else { return nil }
        // Twice the drawn size, for Retina screens.
        let pixels = Int(ceil(size * 2))
        guard pixels > 0,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return full }
        rep.size = NSSize(width: size, height: size)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        // Fit, keeping its shape, as the view's .fit did.
        let source = full.size
        let scale = min(size / max(source.width, 1), size / max(source.height, 1))
        let drawn = NSSize(width: source.width * scale, height: source.height * scale)
        full.draw(in: NSRect(x: (size - drawn.width) / 2, y: (size - drawn.height) / 2,
                             width: drawn.width, height: drawn.height))
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: NSSize(width: size, height: size))
        image.addRepresentation(rep)
        cache.setObject(Entry(data: data, image: image), forKey: key)
        return image
    }
}
