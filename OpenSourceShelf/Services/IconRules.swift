import Foundation
import CoreGraphics
import ImageIO

/// Pure parts of the icon download: the size math, the resize, and the memory of failed downloads.
enum IconRules {
    /// The size that fits inside `maxSide` x `maxSide`, keeping the shape. Never scales up.
    static func fittedSize(width: Double, height: Double, maxSide: Double) -> (width: Int, height: Int) {
        guard width > 0, height > 0 else { return (0, 0) }
        // The smaller ratio, so the longer side lands on maxSide and the other fits inside.
        let ratio = min(1, min(maxSide / width, maxSide / height))
        return (max(1, Int((width * ratio).rounded())), max(1, Int((height * ratio).rounded())))
    }

    /// Returns PNG data that fits inside `maxSide` x `maxSide`, or nil when the data is not an image.
    /// Uses ImageIO and CGContext only, so it is safe to call off the main thread.
    static func resizedPNG(_ data: Data, maxSide: Double) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let size = fittedSize(width: Double(image.width), height: Double(image.height), maxSide: maxSide)
        guard size.width > 0 else { return nil }
        guard let context = CGContext(data: nil, width: size.width, height: size.height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        guard let scaled = context.makeImage() else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, scaled, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }

    /// How long a failed avatar is left alone. A missing or broken avatar rarely fixes itself in a day.
    static let retryAfter: TimeInterval = 24 * 60 * 60

    static func shouldRetry(failedAt: Date?, now: Date) -> Bool {
        guard let failedAt else { return true }
        return now.timeIntervalSince(failedAt) >= retryAfter
    }
}

/// Remembers which GitHub owners had no usable avatar, kept in UserDefaults so a relaunch
/// does not ask again. The avatar belongs to the owner, so one entry covers all their repos.
struct IconFailureLog {
    let defaults: UserDefaults
    let key: String

    init(defaults: UserDefaults = .standard, key: String = "reshelf.iconFetchFailures") {
        self.defaults = defaults
        self.key = key
    }

    private func load() -> [String: Date] {
        defaults.dictionary(forKey: key) as? [String: Date] ?? [:]
    }

    func shouldTry(owner: String, now: Date = Date()) -> Bool {
        IconRules.shouldRetry(failedAt: load()[owner.lowercased()], now: now)
    }

    func recordFailure(owner: String, now: Date = Date()) {
        var all = load()
        all[owner.lowercased()] = now
        defaults.set(all, forKey: key)
    }

    func clear(owner: String) {
        var all = load()
        guard all.removeValue(forKey: owner.lowercased()) != nil else { return }
        defaults.set(all, forKey: key)
    }
}

/// Which avatar downloads run (review A17): the avatar belongs to the owner,
/// so one download covers all their repos, and at most `limit` run at once.
/// Not thread-safe; IconFetcher keeps it behind a lock.
struct IconQueue {
    let limit: Int
    /// Owner key (lowercased) to the repos waiting for that avatar.
    private(set) var waiting: [String: [UUID]] = [:]
    /// Owner key to the owner as written in the link, for the download URL.
    private(set) var spelling: [String: String] = [:]
    /// Owners not started yet, oldest first.
    private(set) var queued: [String] = []
    private(set) var running = Set<String>()

    init(limit: Int) { self.limit = limit }

    /// Adds a repo. Returns the owners to start downloading now.
    mutating func add(_ id: UUID, owner: String) -> [String] {
        let key = owner.lowercased()
        if waiting[key] == nil {
            waiting[key] = []
            spelling[key] = owner
            queued.append(key)
        }
        if !(waiting[key]?.contains(id) ?? false) { waiting[key]?.append(id) }
        return startable()
    }

    /// A download ended. Returns the repos it covers and the owners to start next.
    mutating func finish(owner: String) -> (projects: [UUID], start: [String]) {
        let key = owner.lowercased()
        running.remove(key)
        let projects = waiting.removeValue(forKey: key) ?? []
        spelling.removeValue(forKey: key)
        return (projects, startable())
    }

    func owner(for key: String) -> String { spelling[key] ?? key }

    private mutating func startable() -> [String] {
        var start: [String] = []
        while running.count < limit, !queued.isEmpty {
            let key = queued.removeFirst()
            running.insert(key)
            start.append(key)
        }
        return start
    }
}
