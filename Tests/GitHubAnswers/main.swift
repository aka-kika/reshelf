import Foundation

// Run twice on the same folder: "first", then "again" (a new launch).
let phase = CommandLine.arguments[1]
let base = "http://127.0.0.1:" + CommandLine.arguments[2]
let folder = URL(fileURLWithPath: CommandLine.arguments[3], isDirectory: true)
let token = "ghp_TESTtokenTESTtokenTESTtoken"
var failures = 0

func check(_ what: String, _ ok: Bool, _ got: String = "") {
    print(ok ? "ok   \(what)" : "FAIL \(what) \(got)")
    if !ok { failures += 1 }
}

let answers = GitHubRequests.makeAnswers(in: folder.appendingPathComponent("github", isDirectory: true))

func request(_ path: String, accept: String = "application/vnd.github.v3+json") -> URLRequest {
    var request = URLRequest(url: URL(string: base + path)!)
    request.setValue(accept, forHTTPHeaderField: "Accept")
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    return request
}

func ask(_ path: String, accept: String = "application/vnd.github.v3+json") async -> (status: Int, text: String) {
    let (data, response) = try! await GitHubRequests.data(for: request(path, accept: accept), answers: answers)
    return ((response as! HTTPURLResponse).statusCode, String(decoding: data, as: UTF8.self))
}

func log() async -> [String] {
    let (data, _) = try! await GitHubRequests.session.data(from: URL(string: base + "/log")!)
    return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
}

/// How many files under `folder` hold the token.
func filesWithToken(_ folder: URL) -> (files: Int, withToken: Int) {
    let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?
        .compactMap { $0 as? URL } ?? []
    let read = all.compactMap { try? Data(contentsOf: $0) }
    return (read.count, read.filter { $0.range(of: Data(token.utf8)) != nil }.count)
}

if phase == "first" {
    let one = await ask("/repos/a")
    check("the first ask downloads the answer", one.status == 200 && one.text.hasPrefix("/repos/a v1"))
    let two = await ask("/repos/a")
    check("the second ask gives the same answer", two.status == 200 && two.text == one.text)
    var seen = await log()
    check("GitHub was asked both times, the second said not changed",
          seen == ["200 /repos/a token", "304 /repos/a token"], "\(seen)")

    _ = await ask("/repos/both")
    let raw = await ask("/repos/both", accept: "application/vnd.github.raw")
    check("the same link in another format is never mixed up", raw.text.contains("github.raw"), raw.text.prefix(60).description)

    let missing = await ask("/repos/missing")
    check("a missing repo is passed on as 404", missing.status == 404)
    _ = await ask("/repos/missing")
    seen = await log()
    check("a 404 is never kept", seen.suffix(2) == ["404 /repos/missing token", "404 /repos/missing token"], "\(seen)")

    let renamed = await ask("/old/b")
    let renamedAgain = await ask("/old/b")
    check("a renamed repo answers the same twice", renamed.status == 200 && renamedAgain.text == renamed.text)

    // The whole shelf: every answer still there the second time.
    _ = await log()
    for round in 1...2 {
        for start in stride(from: 0, to: 1300, by: 6) {
            await withTaskGroup(of: Void.self) { group in
                for i in start..<min(start + 6, 1300) { group.addTask { _ = await ask("/repos/shelf\(i)") } }
            }
        }
        let counts = await log()
        let full = counts.filter { $0.hasPrefix("200") }.count
        check(round == 1 ? "1,300 repos: all downloaded once" : "1,300 repos again: none downloaded",
              counts.count == 1300 && full == (round == 1 ? 1300 : 0), "\(full) of \(counts.count)")
        if round == 1 { try! await Task.sleep(for: .seconds(2)) }
    }
    try! await Task.sleep(for: .seconds(3))
} else {
    _ = await log()
    let kept = await ask("/repos/a")
    var seen = await log()
    check("after a new launch the answer is still kept", seen == ["304 /repos/a token"] && kept.text.hasPrefix("/repos/a v1"), "\(seen)")
    _ = try! await GitHubRequests.session.data(from: URL(string: base + "/change")!)
    let new = await ask("/repos/a")
    check("a changed repo gives the new answer", new.text.hasPrefix("/repos/a v2"), new.text.prefix(40).description)
    seen = await log()
    check("and it was downloaded", seen == ["200 /repos/a token"], "\(seen)")
    try! await Task.sleep(for: .seconds(3))

    let ours = filesWithToken(folder)
    check("the kept answers hold no token (\(ours.files) files)", ours.files > 0 && ours.withToken == 0, "\(ours.withToken) files")

    // The old way, to know that this test would see a token: macOS's own cache.
    let old = folder.deletingLastPathComponent().appendingPathComponent("old", isDirectory: true)
    let config = URLSessionConfiguration.default
    config.urlCache = URLCache(memoryCapacity: 500_000, diskCapacity: 20_000_000, directory: old)
    let shared = URLSession(configuration: config)
    for i in 0..<20 { _ = try! await shared.data(for: request("/repos/old\(i)")) }
    for _ in 0..<20 where filesWithToken(old).withToken == 0 { try! await Task.sleep(for: .milliseconds(500)) }
    check("macOS's own cache does save the token", filesWithToken(old).withToken > 0)

    // Clearing what older builds left, once, and nothing else in the folder.
    let left = folder.deletingLastPathComponent().appendingPathComponent("left", isDirectory: true)
    let files = FileManager.default
    try! files.createDirectory(at: left.appendingPathComponent("fsCachedData"), withIntermediateDirectories: true)
    try! files.createDirectory(at: left.appendingPathComponent("github"), withIntermediateDirectories: true)
    for name in ["Cache.db", "Cache.db-wal", "Cache.db-shm", "fsCachedData/x", "github/Cache.db", "other"] {
        try! Data(token.utf8).write(to: left.appendingPathComponent(name))
    }
    let suite = "reshelf.test.answers.\(ProcessInfo.processInfo.processIdentifier)"
    let defaults = UserDefaults(suiteName: suite)!
    GitHubRequests.removeOldCache(in: left, defaults: defaults)
    let names = try! files.contentsOfDirectory(atPath: left.path).sorted()
    check("the old cache is deleted, the rest stays", names == ["github", "other"], "\(names)")
    try! Data("new".utf8).write(to: left.appendingPathComponent("Cache.db"))
    GitHubRequests.removeOldCache(in: left, defaults: defaults)
    check("only once", files.fileExists(atPath: left.appendingPathComponent("Cache.db").path))
    defaults.removePersistentDomain(forName: suite)
}
exit(failures == 0 ? 0 : 1)
