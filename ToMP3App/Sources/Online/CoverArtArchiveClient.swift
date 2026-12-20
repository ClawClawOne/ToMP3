import Foundation

struct CoverArtArchiveClient: Sendable {
    var fetcher: HTTPFetcher
    var baseURL = URL(string: "https://coverartarchive.org")!

    init(fetcher: HTTPFetcher? = nil) {
        self.fetcher = fetcher ?? HTTPFetcher(session: HTTPFetcher.makeSession(), limiter: RateLimiter(interval: 0.25))
    }

    static func sniffMime(_ d: Data) -> String? {
        if d.starts(with: [0xFF, 0xD8, 0xFF]) { return "image/jpeg" }
        if d.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "image/png" }
        return nil
    }

    private func image(path: String) async throws -> CoverArt? {
        let url = baseURL.appendingPathComponent(path)
        do {
            let (data, resp) = try await fetcher.get(url, accept: "image/*")
            guard !data.isEmpty else { return nil }
            let mime = Self.sniffMime(data) ?? resp.mimeType ?? "image/jpeg"
            guard mime.hasPrefix("image/") else { return nil }
            return CoverArt(data: data, mime: mime, source: .online)
        } catch OnlineError.notFound { return nil }
    }

    /// front-500, then front, for the release; then the same for the release group. nil = absent (404).
    func fetchFront(releaseID: String, releaseGroupID: String?) async throws -> CoverArt? {
        var paths = ["release/\(releaseID)/front-500", "release/\(releaseID)/front"]
        if let g = releaseGroupID {
            paths += ["release-group/\(g)/front-500", "release-group/\(g)/front"]
        }
        for p in paths { if let c = try await image(path: p) { return c } }
        return nil
    }
}
