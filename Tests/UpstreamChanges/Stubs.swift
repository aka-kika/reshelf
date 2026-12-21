import Foundation

// GitHub for the test: counts the requests and answers with `reply`.
enum QuickCaptureService {
    nonisolated(unsafe) static var requests: [URL] = []
    nonisolated(unsafe) static var reply = Data("[]".utf8)
    static func getJSON(from url: URL, context: String,
                        accept: String = "application/vnd.github.v3+json") async throws -> Data {
        requests.append(url)
        return reply
    }
}
