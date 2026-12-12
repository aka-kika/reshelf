import Foundation

/// The file handling both agent inboxes share (`used-inbox.jsonl` and
/// `fits-inbox.jsonl`): rename before reading, hold a line still being
/// written, put waiting lines back without doubling them, keep unusable lines
/// in a `.rejected.jsonl` file, append with O_APPEND. One copy, so a fix lands
/// in both at once (review C, M41). What a line means stays in `UsedInbox` and
/// `FitsInbox`.
struct AgentInbox<Entry: Codable & Hashable> {
    /// What the inbox looked like after the last pass that left nothing but
    /// waiting lines, with the catalog keys at that time. Memory only: while
    /// none of it changes, a pass has nothing new to do (the file is not
    /// renamed and rewritten on every activation).
    struct QuietState: Equatable {
        var path: String
        var size: Int
        var modified: Date?
        var catalog: Set<String>
        /// A cheap stamp of the catalog (`revision`); nil: none.
        var revision: String?
    }

    let fileURL: URL
    let classify: (String) -> (entries: [Entry], rejected: [String])

    /// What `apply` did with the entries: how many it applied and the ones
    /// that wait. Nil when its save failed: the files stay for next time.
    struct Applied {
        var count: Int
        var waiting: [Entry]
    }

    /// Reads and applies the file. The file is renamed first, so a line an
    /// agent adds meanwhile lands in a new file and is read next time; a
    /// renamed file left by a crash is read too. Safe to run again after it
    /// stopped in the middle: a line is put back only when the inbox does not
    /// hold it already. Lines that cannot be used go to the rejected file,
    /// never deleted. `catalog` is what the waiting lines wait for (the shelf,
    /// or her repos): when neither it nor the file changed, nothing is read.
    /// `revision` is a cheap stamp that changes whenever the catalog may have
    /// (nil when it cannot tell): while it and the file stay the same, the
    /// catalog is not even read (review C, M4 D-P3: 50 ms at 3,000 repos on
    /// every return to the app while one line waited).
    @MainActor
    func drain(quiet: inout QuietState?, revision: () -> String? = { nil },
               catalog: () -> Set<String>, apply: ([Entry]) -> Applied?) -> Int {
        let fm = FileManager.default
        let inbox = fileURL
        let folder = inbox.deletingLastPathComponent()
        let stem = inbox.deletingPathExtension().lastPathComponent
        func readingList() -> [URL] {
            ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.lastPathComponent.hasPrefix(stem + ".") && $0.pathExtension == "reading" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
        }
        let inboxExists = fm.fileExists(atPath: inbox.path)
        if readingList().isEmpty {
            guard inboxExists else { quiet = nil; return 0 }
        }
        let stamp = revision()
        var keys: Set<String>?
        if readingList().isEmpty, let now = InboxText.stamp(of: inbox), var q = quiet,
           q.path == inbox.path, q.size == now.size, q.modified == now.modified {
            if let stamp, q.revision == stamp { return 0 }
            let read = catalog()
            if q.catalog == read {
                q.revision = stamp
                quiet = q
                return 0
            }
            keys = read
        }
        let catalogKeys = keys ?? catalog()
        quiet = nil
        if inboxExists {
            let reading = folder.appendingPathComponent("\(stem).\(UUID().uuidString).reading")
            try? fm.moveItem(at: inbox, to: reading)
        }
        let readingFiles = readingList()
        guard !readingFiles.isEmpty else { return 0 }

        var entries: [Entry] = []
        var seenEntries = Set<Entry>()
        var rejected: [String] = []
        var seenRejected = Set<String>()
        var readBytes: [URL: Int] = [:]
        var held = Set<URL>()
        for file in readingFiles {
            let data = (try? Data(contentsOf: file)) ?? Data()
            readBytes[file] = data.count
            let modified = (try? fm.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
            let (text, isHeld) = InboxText.finishedText(data, modified: modified)
            if isHeld { held.insert(file) }
            let parts = classify(text)
            for entry in parts.entries where seenEntries.insert(entry).inserted { entries.append(entry) }
            for line in parts.rejected where seenRejected.insert(line).inserted { rejected.append(line) }
        }
        guard let result = apply(entries) else { return 0 }
        // Put the waiting and the unusable lines safely away before any file
        // is removed; if that fails the files stay and the next pass retries.
        guard putBack(result.waiting), appendRejected(rejected) else { return result.count }
        // A file that grew since it was read (an agent had it open before the
        // rename) or ends in a line still being written stays for next time.
        var allGone = true
        for file in readingFiles {
            let size = (try? Data(contentsOf: file))?.count
            if held.contains(file) || size != readBytes[file] || (try? fm.removeItem(at: file)) == nil {
                allGone = false
            }
        }
        if allGone, let now = InboxText.stamp(of: inbox) {
            quiet = QuietState(path: inbox.path, size: now.size, modified: now.modified,
                               catalog: catalogKeys, revision: stamp)
        }
        return result.count
    }

    /// Appends entries to the inbox (lines that wait), skipping any it already
    /// holds, so a second pass never doubles a line.
    @discardableResult
    func putBack(_ entries: [Entry]) -> Bool {
        let present = Set(classify((try? String(contentsOf: fileURL, encoding: .utf8)) ?? "").entries)
        var fresh: [Entry] = []
        var seen = present
        for entry in entries where seen.insert(entry).inserted { fresh.append(entry) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let lines = fresh.compactMap { try? encoder.encode($0) }
            .compactMap { String(data: $0, encoding: .utf8) }
        return InboxText.appendLines(lines, to: fileURL)
    }

    /// Lines that could not be read, kept next to the inbox for her to look at.
    var rejectedURL: URL {
        let stem = fileURL.deletingPathExtension().lastPathComponent
        return fileURL.deletingLastPathComponent().appendingPathComponent("\(stem).rejected.jsonl")
    }

    @discardableResult
    func appendRejected(_ lines: [String]) -> Bool {
        guard !lines.isEmpty else { return true }
        let present = Set(((try? String(contentsOf: rejectedURL, encoding: .utf8)) ?? "")
            .split(whereSeparator: \.isNewline).map(String.init))
        return InboxText.appendLines(lines.filter { !present.contains($0) }, to: rejectedURL)
    }
}

/// The parts of the inbox handling that do not depend on the kind of line.
enum InboxText {
    /// A last line with no newline yet may be the skill still writing it; it
    /// waits this long before it counts as a finished (broken) line.
    static let unfinishedLineGrace: TimeInterval = 60

    static func stamp(of url: URL) -> (size: Int, modified: Date?)? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        return ((attrs[.size] as? NSNumber)?.intValue ?? 0, attrs[.modificationDate] as? Date)
    }

    /// The text up to the last newline, plus an unfinished last line unless it
    /// is young enough that someone may still be writing it (`held`).
    static func finishedText(_ data: Data, modified: Date?, now: Date = Date()) -> (text: String, held: Bool) {
        guard let last = data.lastIndex(of: 0x0A) else {
            return heldOrFinished(whole: data, finished: Data(), tail: data, modified: modified, now: now)
        }
        let finished = data[data.startIndex...last]
        let tail = data[data.index(after: last)...]
        return heldOrFinished(whole: data, finished: Data(finished), tail: Data(tail), modified: modified, now: now)
    }

    /// When each unfinished last line of a file dated in the future was first
    /// seen (second look 7), keyed by the line itself.
    private static let futureLock = NSLock()
    nonisolated(unsafe) private static var futureTailFirstSeen: [Data: Date] = [:]

    private static func heldOrFinished(whole: Data, finished: Data, tail: Data, modified: Date?, now: Date) -> (String, Bool) {
        let tailText = String(decoding: tail, as: UTF8.self)
        if tailText.allSatisfy(\.isWhitespace) { return (String(decoding: finished, as: UTF8.self), false) }
        // A file written in the last minute is held.
        if let modified, case let age = now.timeIntervalSince(modified), age >= 0, age < unfinishedLineGrace {
            return (String(decoding: finished, as: UTF8.self), true)
        }
        // A date in the future (the clock stepped back while the skill wrote,
        // a copied file): held for the same grace from when this line was
        // first seen, so a writer still at work is not cut off, then let go,
        // never held forever (review C, M26).
        if let modified, modified > now {
            futureLock.lock(); defer { futureLock.unlock() }
            futureTailFirstSeen = futureTailFirstSeen.filter { now.timeIntervalSince($0.value) < 3600 }
            let firstSeen = futureTailFirstSeen[tail] ?? now
            if now.timeIntervalSince(firstSeen) < unfinishedLineGrace {
                futureTailFirstSeen[tail] = firstSeen
                return (String(decoding: finished, as: UTF8.self), true)
            }
            futureTailFirstSeen[tail] = nil
        }
        return (String(decoding: whole, as: UTF8.self), false)
    }

    /// Appends with O_APPEND, as the skill does, so a line the skill writes at
    /// the same moment is never overwritten (review A16: seek-then-write could
    /// land on it, and an atomic write of a new file could replace one the
    /// skill had just made). A file that does not end in a newline gets one first.
    static func appendLines(_ lines: [String], to url: URL) -> Bool {
        guard !lines.isEmpty else { return true }
        var text = lines.joined(separator: "\n") + "\n"
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        let fd = open(url.path, O_RDWR | O_APPEND | O_CREAT, 0o644)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        let end = lseek(fd, 0, SEEK_END)
        if end > 0 {
            var last: UInt8 = 0
            if pread(fd, &last, 1, end - 1) == 1, last != 0x0A { text = "\n" + text }
        }
        var bytes = Array(text.utf8)[...]
        while !bytes.isEmpty {
            let written = bytes.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
            if written < 0 {
                if errno == EINTR { continue }
                return false
            }
            bytes = bytes.dropFirst(written)
        }
        return true
    }
}
