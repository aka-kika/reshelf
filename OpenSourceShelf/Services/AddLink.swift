import Foundation

/// `reshelf://add?url=<github url>[&note=<words>]`: what another app or an agent
/// hands over. The note is Kika's own words (why she saved the repo) and lands in
/// the repo's personal note ("Why I Saved This"); the plain link works without it.
struct AddLink: Equatable {
    let url: String
    let note: String?

    /// nil for any link that is not `reshelf://add` with a GitHub repo in `url`.
    static func parse(_ link: URL) -> AddLink? {
        guard link.scheme?.lowercased() == "reshelf",
              link.host?.lowercased() == "add",
              let items = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems,
              let raw = items.first(where: { $0.name == "url" })?.value,
              !GitHubRepositoryURL.dedupKey(for: raw).isEmpty else { return nil }
        let note = items.first(where: { $0.name == "note" })?.value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return AddLink(url: raw, note: (note?.isEmpty ?? true) ? nil : note)
    }

    /// The personal note after adding `note` to what is there: never replaces her
    /// words, adds the new ones below a blank line, and leaves the note alone when
    /// it already holds them (the same link sent twice).
    static func noteAdding(_ note: String, to existing: String) -> String {
        let current = existing.trimmingCharacters(in: .whitespacesAndNewlines)
        if current.isEmpty { return note }
        if current.contains(note) { return existing }
        return current + "\n\n" + note
    }
}
