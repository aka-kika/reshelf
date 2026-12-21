import Foundation

var failures = 0
func check(_ name: String, _ ok: Bool) {
    print((ok ? "PASS: " : "FAIL: ") + name)
    if !ok { failures += 1 }
}

func commit(_ sha: String, _ message: String, parents: Int = 1, date: String = "2026-12-20T14:32:49Z") -> String {
    let p = (0..<parents).map { "{\"sha\":\"p\($0)\"}" }.joined(separator: ",")
    let m = message.replacingOccurrences(of: "\n", with: "\\n")
    return "{\"sha\":\"\(sha)\",\"parents\":[\(p)],\"commit\":{\"message\":\"\(m)\",\"committer\":{\"date\":\"\(date)\"}}}"
}
func list(_ items: [String]) -> Data { Data("[\(items.joined(separator: ","))]".utf8) }
let compare = URL(string: "https://github.com/o/r/compare/aaa...fff")!

// Newest first, up to the clone's commit; merges left out; one line each.
let short = list([commit("fff", "Add the thing\n\nLong body"),
                  commit("eee", "Merge pull request #12 from x/y", parents: 2),
                  commit("ddd", "Fix the other thing"),
                  commit("aaa", "Where the clone is"),
                  commit("999", "Older, already in the clone")])
let s = UpstreamChanges.summary(from: short, localSHA: "AAA", compareURL: compare)
check("titles newest first, merges left out", s?.changes.map(\.title) == ["Add the thing", "Fix the other thing"])
check("nothing older than the clone's commit", s?.changes.contains { $0.title.hasPrefix("Older") } == false)
check("all of it shown: no 'more'", s?.hasMore == false)
check("the date is read", s?.changes.first?.date != nil)

// More than five new ones, or the clone's commit not reached: "more".
let many = list((0..<8).map { commit("c\($0)", "Change \($0)") } + [commit("aaa", "Clone")])
let m = UpstreamChanges.summary(from: many, localSHA: "aaa", compareURL: compare)
check("five shown", m?.changes.count == UpstreamChanges.shown)
check("more than five: 'more'", m?.hasMore == true)
let unreached = UpstreamChanges.summary(from: list([commit("c1", "One")]), localSHA: "aaa", compareURL: compare)
check("the clone's commit not in the page: 'more'", unreached?.hasMore == true && unreached?.changes.count == 1)

// The same title twice shows once; an empty answer is still a summary.
let twice = UpstreamChanges.summary(from: list([commit("b", "Same"), commit("c", "Same"), commit("aaa", "x")]),
                                    localSHA: "aaa", compareURL: compare)
check("one title once", twice?.changes.map(\.title) == ["Same"])
check("not JSON: nil", UpstreamChanges.summary(from: Data("oops".utf8), localSHA: "a", compareURL: compare) == nil)

// GitHub is asked once per repo and commit pair, from upstream's tip.
let done = DispatchSemaphore(value: 0)
Task { @MainActor in
    QuickCaptureService.reply = short
    let first = try? await UpstreamChanges.load(githubURL: "https://github.com/Owner/Repo", localSHA: "aaa", remoteSHA: "fff")
    let again = try? await UpstreamChanges.load(githubURL: "https://github.com/owner/repo.git", localSHA: "aaa", remoteSHA: "fff")
    check("loaded", first?.changes.count == 2 && again == first)
    check("one request for the pair", QuickCaptureService.requests.count == 1)
    check("asked from upstream's tip", QuickCaptureService.requests.first?.absoluteString
          == "https://api.github.com/repos/Owner/Repo/commits?sha=fff&per_page=\(UpstreamChanges.pageSize)")
    check("kept for the session", UpstreamChanges.cached(githubURL: "https://github.com/owner/repo", localSHA: "AAA", remoteSHA: "FFF") != nil)
    check("the link shows every change", first?.compareURL.absoluteString == "https://github.com/Owner/Repo/compare/aaa...fff")
    _ = try? await UpstreamChanges.load(githubURL: "https://github.com/owner/repo", localSHA: "aaa", remoteSHA: "ggg")
    check("a new upstream tip asks again", QuickCaptureService.requests.count == 2)
    check("not a GitHub link: nothing asked",
          (try? await UpstreamChanges.load(githubURL: "https://example.com/x", localSHA: "a", remoteSHA: "b")) == nil
          && QuickCaptureService.requests.count == 2)
    done.signal()
}
while done.wait(timeout: .now()) == .timedOut {
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
}
exit(failures == 0 ? 0 : 1)
