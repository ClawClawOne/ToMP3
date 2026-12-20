import Foundation

/// Decoded MusicBrainz release (richer than ReleaseDetails: status, country, genres, label...).
struct MBRelease: Sendable, Equatable {
    var id: String
    var title: String
    var artist: String
    var artistID: String?
    var releaseGroupID: String?
    var year: Int?
    var status: String?
    var country: String?
    var label: String?
    var genres: [String]
    var luceneScore: Int
    var trackCount: Int?
    var media: [Medium]

    struct Medium: Sendable, Equatable { var position: Int; var tracks: [ReleaseTrack] }

    var details: ReleaseDetails {
        ReleaseDetails(id: id, releaseGroupID: releaseGroupID, title: title, albumArtist: artist,
                       year: year, discTotal: max(media.count, 1),
                       tracks: media.flatMap { $0.tracks })
    }
    var candidate: ReleaseCandidate {
        ReleaseCandidate(id: id, title: title, artist: artist, year: year, trackCount: trackCount, score: luceneScore)
    }
}

// MARK: - DTOs

private struct DTOArtist: Decodable { var id: String?; var name: String? }
private struct DTOCredit: Decodable {
    var name: String?; var joinphrase: String?; var artist: DTOArtist?
}
private struct DTOGenre: Decodable { var name: String; var count: Int? }
private struct DTOGroup: Decodable {
    var id: String?
    var genres: [DTOGenre]?
    var firstReleaseDate: String?
    enum CodingKeys: String, CodingKey { case id, genres; case firstReleaseDate = "first-release-date" }
}
private struct DTORecording: Decodable { var id: String?; var title: String?; var length: Int?
    var artistCredit: [DTOCredit]?
    enum CodingKeys: String, CodingKey { case id, title, length; case artistCredit = "artist-credit" } }
private struct DTOTrack: Decodable {
    var position: Int?; var number: String?; var title: String?; var length: Int?
    var recording: DTORecording?
    var artistCredit: [DTOCredit]?
    enum CodingKeys: String, CodingKey { case position, number, title, length, recording; case artistCredit = "artist-credit" }
}
private struct DTOMedium: Decodable {
    var position: Int?; var trackCount: Int?; var tracks: [DTOTrack]?
    enum CodingKeys: String, CodingKey { case position, tracks; case trackCount = "track-count" }
}
private struct DTOLabelInfo: Decodable { var label: DTOLabel? }
private struct DTOLabel: Decodable { var name: String? }
private struct DTORelease: Decodable {
    var id: String
    var title: String?
    var score: Int?
    var status: String?
    var country: String?
    var date: String?
    var trackCount: Int?
    var artistCredit: [DTOCredit]?
    var releaseGroup: DTOGroup?
    var media: [DTOMedium]?
    var labelInfo: [DTOLabelInfo]?
    var genres: [DTOGenre]?
    enum CodingKeys: String, CodingKey {
        case id, title, score, status, country, date, media, genres
        case trackCount = "track-count"
        case artistCredit = "artist-credit"
        case releaseGroup = "release-group"
        case labelInfo = "label-info"
    }
}
private struct DTOSearch: Decodable { var releases: [DTORelease] }

enum MBParser {
    static func year(_ s: String?) -> Int? {
        guard let s, s.count >= 4, let y = Int(s.prefix(4)), y > 0 else { return nil }
        return y
    }
    private static func credit(_ c: [DTOCredit]?) -> String {
        (c ?? []).map { ($0.name ?? $0.artist?.name ?? "") + ($0.joinphrase ?? "") }.joined()
    }

    private static func map(_ r: DTORelease) -> MBRelease {
        let media: [MBRelease.Medium] = (r.media ?? []).enumerated().map { (i, m) in
            let disc = m.position ?? (i + 1)
            let tracks: [ReleaseTrack] = (m.tracks ?? []).enumerated().map { (j, t) in
                let len = t.length ?? t.recording?.length
                let artist = credit(t.artistCredit).isEmpty ? credit(t.recording?.artistCredit) : credit(t.artistCredit)
                return ReleaseTrack(disc: disc, number: t.position ?? Int(t.number ?? "") ?? (j + 1),
                                    title: t.title ?? t.recording?.title ?? "",
                                    artist: artist, recordingID: t.recording?.id,
                                    duration: len.map { TimeInterval($0) / 1000 })
            }
            return .init(position: disc, tracks: tracks)
        }
        let total = r.trackCount ?? (media.isEmpty ? nil : media.reduce(0) { $0 + $1.tracks.count })
        let genres = (r.genres ?? []) + (r.releaseGroup?.genres ?? [])
        let sorted = genres.sorted { ($0.count ?? 0) > ($1.count ?? 0) }.map { $0.name }
        var seen = Set<String>()
        return MBRelease(
            id: r.id, title: r.title ?? "", artist: credit(r.artistCredit),
            artistID: r.artistCredit?.first?.artist?.id, releaseGroupID: r.releaseGroup?.id,
            year: year(r.date) ?? year(r.releaseGroup?.firstReleaseDate),
            status: r.status, country: r.country, label: r.labelInfo?.compactMap { $0.label?.name }.first,
            genres: sorted.filter { seen.insert($0).inserted }, luceneScore: r.score ?? 0,
            trackCount: total, media: media)
    }

    static func parseSearch(_ data: Data) throws -> [MBRelease] {
        do { return try JSONDecoder().decode(DTOSearch.self, from: data).releases.map(map) }
        catch { throw OnlineError.decoding("\(error)") }
    }
    static func parseRelease(_ data: Data) throws -> MBRelease {
        do { return map(try JSONDecoder().decode(DTORelease.self, from: data)) }
        catch { throw OnlineError.decoding("\(error)") }
    }
}

// MARK: - Client

struct MusicBrainzClient: Sendable {
    var fetcher: HTTPFetcher
    var baseURL = URL(string: "https://musicbrainz.org/ws/2")!

    init(fetcher: HTTPFetcher? = nil) {
        self.fetcher = fetcher ?? HTTPFetcher(session: HTTPFetcher.makeSession(), limiter: RateLimiter(interval: 1.0))
    }

    /// Escapes Lucene special characters: + - && || ! ( ) { } [ ] ^ " ~ * ? : \ /
    static func luceneEscape(_ s: String) -> String {
        let special = Set("+-!(){}[]^\"~*?:\\/&|")
        var out = ""
        for ch in s { if special.contains(ch) { out.append("\\") }; out.append(ch) }
        return out
    }

    static func buildQuery(album: String, artist: String?, trackCount: Int?) -> String {
        var parts: [String] = []
        if let artist, !artist.trimmingCharacters(in: .whitespaces).isEmpty {
            parts.append("artist:\"\(luceneEscape(artist))\"")
        }
        parts.append("release:\"\(luceneEscape(album))\"")
        if let n = trackCount, n > 0 { parts.append("tracks:\(n)") }
        return parts.joined(separator: " AND ")
    }

    private static let queryAllowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    func searchURL(query: String, limit: Int = 5) -> URL {
        var c = URLComponents(url: baseURL.appendingPathComponent("release"), resolvingAgainstBaseURL: false)!
        let q = query.addingPercentEncoding(withAllowedCharacters: Self.queryAllowed) ?? query
        c.percentEncodedQuery = "query=\(q)&fmt=json&limit=\(limit)"
        return c.url!
    }

    func lookupURL(id: String) -> URL {
        var c = URLComponents(url: baseURL.appendingPathComponent("release/\(id)"), resolvingAgainstBaseURL: false)!
        c.percentEncodedQuery = "inc=recordings+artist-credits+release-groups+labels+genres&fmt=json"
        return c.url!
    }

    /// Search with degraded retries (F17): full, then without tracks, then without artist.
    func search(album: String, artist: String, trackCount: Int?) async throws -> (releases: [MBRelease], raw: Data) {
        var attempts: [(String?, Int?)] = [(artist, trackCount)]
        if trackCount != nil { attempts.append((artist, nil)) }
        if !artist.isEmpty { attempts.append((nil, nil)) }
        var lastRaw = Data()
        for (a, n) in attempts {
            let url = searchURL(query: Self.buildQuery(album: album, artist: a, trackCount: n))
            let (data, _) = try await fetcher.get(url, accept: "application/json")
            lastRaw = data
            let r = try MBParser.parseSearch(data)
            if !r.isEmpty { return (r, data) }
        }
        return ([], lastRaw)
    }

    func lookupData(id: String) async throws -> Data {
        try await fetcher.get(lookupURL(id: id), accept: "application/json").0
    }
}
