import XCTest
@testable import ToMP3

final class MockURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) -> (Int, [String: String], Data))?
    nonisolated(unsafe) static var requests: [URLRequest] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        MockURLProtocol.requests.append(request)
        let (code, headers, data) = MockURLProtocol.handler?(request) ?? (500, [:], Data())
        let resp = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: headers)!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

enum Fixtures {
    static let search = """
    {"created":"2026-01-01T00:00:00.000Z","count":2,"offset":0,"releases":[
     {"id":"b4d1e1c3-0000-4000-8000-000000000001","score":100,"status-id":"x","status":"Official","title":"OK Computer","country":"GB","date":"1997-05-21","track-count":12,
      "artist-credit":[{"name":"Radiohead","artist":{"id":"a74b1b7f-71a5-4011-9441-d0b5e4122711","name":"Radiohead"}}],
      "release-group":{"id":"b1392450-e666-3926-a536-22c65f834433","title":"OK Computer"}},
     {"id":"b4d1e1c3-0000-4000-8000-000000000002","score":90,"status":"Official","title":"OK Computer OKNOTOK 1997 2017","date":"2017","track-count":23,
      "artist-credit":[{"name":"Radiohead","joinphrase":"","artist":{"id":"a74b1b7f-71a5-4011-9441-d0b5e4122711","name":"Radiohead"}}]}]}
    """
    static let lookup = """
    {"id":"b4d1e1c3-0000-4000-8000-000000000001","title":"OK Computer","status":"Official","country":"GB","date":"1997-05-21",
     "artist-credit":[{"name":"Radiohead","joinphrase":"","artist":{"id":"a74b1b7f-71a5-4011-9441-d0b5e4122711","name":"Radiohead"}}],
     "release-group":{"id":"b1392450-e666-3926-a536-22c65f834433","first-release-date":"1997-05-21","genres":[{"name":"alternative rock","count":5},{"name":"art rock","count":9}]},
     "label-info":[{"label":{"name":"Parlophone"}}],
     "media":[{"position":1,"track-count":3,"tracks":[
       {"position":1,"number":"1","title":"Airbag","length":284000,"recording":{"id":"rec-1","title":"Airbag","length":284000},"artist-credit":[{"name":"Radiohead","joinphrase":""}]},
       {"position":2,"number":"2","title":"Paranoid Android","length":387000,"recording":{"id":"rec-2","title":"Paranoid Android","length":387000}},
       {"position":3,"number":"3","title":"Subterranean Homesick Alien","length":null,"recording":{"id":"rec-3","title":"Subterranean Homesick Alien","length":267000}}]}]}
    """
}

final class OnlineTests: XCTestCase {
    var tmp: URL!
    override func setUp() {
        MockURLProtocol.handler = nil; MockURLProtocol.requests = []
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("tomp3-test-\(UUID().uuidString)")
    }
    override func tearDown() { try? FileManager.default.removeItem(at: tmp) }

    func fetcher(interval: TimeInterval = 0) -> HTTPFetcher {
        HTTPFetcher(session: HTTPFetcher.makeSession(protocolClasses: [MockURLProtocol.self]),
                    limiter: RateLimiter(interval: interval), maxAttempts: 3, maxRetryDelay: 0, defaultRetryDelay: 0)
    }
    func provider() -> MusicBrainzProvider {
        let f = fetcher()
        return MusicBrainzProvider(mb: MusicBrainzClient(fetcher: f), caa: CoverArtArchiveClient(fetcher: f),
                                   cache: DiskCache(directory: tmp), checkReachability: false)
    }
    func album() -> Album {
        let mk = { (n: Int, t: String, d: Double) in
            Track(sourceURL: URL(fileURLWithPath: "/x\(n).flac"), title: t, artist: "Radiohead", album: "OK Computer",
                  albumArtist: "Radiohead", year: 1997, trackNumber: n, trackTotal: 3, duration: d)
        }
        return Album(title: "OK Computer", albumArtist: "Radiohead", year: 1997,
                     tracks: [mk(1, "Airbag", 284), mk(2, "Paranoid Android", 387.5), mk(3, "Subterranean Homesick Alien", 267)])
    }

    func testLuceneEscape() {
        XCTAssertEqual(MusicBrainzClient.luceneEscape("AC/DC: (Live) \"x\" a&&b"), "AC\\/DC\\: \\(Live\\) \\\"x\\\" a\\&\\&b")
    }

    func testQueryAndURL() {
        let c = MusicBrainzClient(fetcher: fetcher())
        let q = MusicBrainzClient.buildQuery(album: "OK Computer", artist: "Radiohead", trackCount: 12)
        XCTAssertEqual(q, "artist:\"Radiohead\" AND release:\"OK Computer\" AND tracks:12")
        let url = c.searchURL(query: "release:\"a+b\"").absoluteString
        XCTAssertTrue(url.contains("fmt=json") && url.contains("limit=5") && url.contains("%2B"))
        XCTAssertTrue(c.lookupURL(id: "abc").absoluteString.contains("inc=recordings+artist-credits+release-groups+labels+genres"))
    }

    func testSearchParsing() async throws {
        MockURLProtocol.handler = { _ in (200, [:], Data(Fixtures.search.utf8)) }
        let r = try await provider().searchCandidates(albumTitle: "OK Computer", artist: "Radiohead", trackCount: 12)
        XCTAssertEqual(r.count, 2)
        XCTAssertEqual(r[0].title, "OK Computer"); XCTAssertEqual(r[0].artist, "Radiohead")
        XCTAssertEqual(r[0].year, 1997); XCTAssertEqual(r[0].trackCount, 12); XCTAssertEqual(r[0].score, 100)
        XCTAssertEqual(MockURLProtocol.requests[0].value(forHTTPHeaderField: "User-Agent"), "ToMP3/1.0 (https://github.com/ClawClawOne/ToMP3)")
        XCTAssertEqual(MockURLProtocol.requests[0].value(forHTTPHeaderField: "Accept"), "application/json")
    }

    func testDegradedSearchRetries() async throws {
        MockURLProtocol.handler = { req in
            let q = req.url!.absoluteString
            return (200, [:], Data((q.contains("tracks") ? "{\"releases\":[]}" : Fixtures.search).utf8))
        }
        let r = try await provider().searchCandidates(albumTitle: "OK Computer", artist: "Radiohead", trackCount: 99)
        XCTAssertEqual(r.count, 2)
        XCTAssertEqual(MockURLProtocol.requests.count, 2)
    }

    func testLookupAndCache() async throws {
        MockURLProtocol.handler = { _ in (200, [:], Data(Fixtures.lookup.utf8)) }
        let p = provider()
        let d = try await p.lookupRelease(id: "b4d1e1c3-0000-4000-8000-000000000001")
        XCTAssertEqual(d.tracks.count, 3); XCTAssertEqual(d.tracks[0].duration, 284)
        XCTAssertEqual(d.tracks[2].duration, 267)   // falls back to recording length
        XCTAssertEqual(d.releaseGroupID, "b1392450-e666-3926-a536-22c65f834433")
        XCTAssertEqual(d.tracks[0].recordingID, "rec-1")
        let full = try await p.lookupFull(id: "b4d1e1c3-0000-4000-8000-000000000001")
        XCTAssertEqual(full.genres, ["art rock", "alternative rock"]); XCTAssertEqual(full.label, "Parlophone")
        XCTAssertEqual(MockURLProtocol.requests.count, 1, "second call must hit disk cache")
    }

    func testRetryOn503ThenSuccess() async throws {
        nonisolated(unsafe) var n = 0
        MockURLProtocol.handler = { _ in n += 1; return n < 3 ? (503, ["Retry-After": "0"], Data()) : (200, [:], Data(Fixtures.search.utf8)) }
        let r = try await provider().searchCandidates(albumTitle: "a", artist: "b", trackCount: nil)
        XCTAssertEqual(r.count, 2); XCTAssertEqual(n, 3)
    }

    func testRateLimitedGivesUp() async {
        MockURLProtocol.handler = { _ in (429, ["Retry-After": "0"], Data()) }
        do { _ = try await provider().lookupRelease(id: "x"); XCTFail() }
        catch { XCTAssertEqual(error as? OnlineError, .rateLimited) }
    }

    func testRateLimiterSpacing() async throws {
        let l = RateLimiter(interval: 0.2)
        let t0 = Date()
        for _ in 0..<3 { try await l.acquire() }
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(t0), 0.38)
    }

    func testOfflineMapping() async {
        MockURLProtocol.handler = nil
        final class Fail: URLProtocol {
            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for r: URLRequest) -> URLRequest { r }
            override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)) }
            override func stopLoading() {}
        }
        let f = HTTPFetcher(session: HTTPFetcher.makeSession(protocolClasses: [Fail.self]), limiter: nil)
        do { _ = try await f.get(URL(string: "https://x.test")!, accept: "application/json"); XCTFail() }
        catch { XCTAssertEqual(error as? OnlineError, .offline) }
    }

    func testCoverFallbackAndNegativeCache() async throws {
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3])
        MockURLProtocol.handler = { req in
            let u = req.url!.absoluteString
            if u.contains("release-group/") && u.hasSuffix("front-500") { return (200, ["Content-Type": "image/jpeg"], jpeg) }
            return (404, [:], Data())
        }
        let p = provider()
        let c = try await p.fetchCover(releaseID: "r1", releaseGroupID: "g1")
        XCTAssertEqual(c?.mime, "image/jpeg"); XCTAssertEqual(c?.source, .online)
        XCTAssertEqual(MockURLProtocol.requests.count, 3)

        MockURLProtocol.handler = { _ in (404, [:], Data()) }
        MockURLProtocol.requests = []
        let none = try await p.fetchCover(releaseID: "r2", releaseGroupID: nil)
        XCTAssertNil(none)
        let again = try await p.fetchCover(releaseID: "r2", releaseGroupID: nil)
        XCTAssertNil(again)
        XCTAssertEqual(MockURLProtocol.requests.count, 2, "404 on front-500 and front, then negative cache")
    }

    func testCacheTTLExpiry() {
        let c = DiskCache(directory: tmp)
        c.set("k", data: Data([1]))
        XCTAssertNotNil(c.get("k", ttl: 60))
        XCTAssertNil(c.get("k", ttl: -1))
    }

    func testScorerPerfectAndMismatch() throws {
        let rel = try MBParser.parseRelease(Data(Fixtures.lookup.utf8))
        let s = MatchScorer()
        let good = s.evaluate(album: album(), details: rel.details,
                              extras: .init(luceneScore: 100, status: rel.status, country: rel.country))
        XCTAssertGreaterThan(good.total, 90)
        var other = rel.details
        other.title = "Kid A"; other.albumArtist = "Someone Else"
        other.tracks = other.tracks.map { var t = $0; t.title = "Zzz"; t.duration = 10; return t } + [other.tracks[0]]
        let bad = s.evaluate(album: album(), details: other, extras: .init(luceneScore: 20))
        XCTAssertLessThan(bad.total, 40)
        XCTAssertGreaterThan(s.score(album: album(), details: rel.details), 0.9)
        XCTAssertEqual(s.autoSelect([95, 70, 60]), 0)
        XCTAssertNil(s.autoSelect([95, 85]))
        XCTAssertNil(s.autoSelect([75, 20]))
    }

    func testScorerPenaltiesAndNormalize() throws {
        XCTAssertEqual(MatchScorer.normalize("Héllo, Wörld (feat. X)!"), "hello world")
        var d = try MBParser.parseRelease(Data(Fixtures.lookup.utf8)).details
        let base = MatchScorer().evaluate(album: album(), details: d, extras: .init()).total
        d.title = "OK Computer (Deluxe Edition)"
        let pen = MatchScorer().evaluate(album: album(), details: d, extras: .init())
        XCTAssertTrue(pen.penalties.contains("deluxe")); XCTAssertLessThan(pen.total, base)
    }

    func testDiffDefaults() throws {
        var a = album(); a.year = nil; a.tracks[1].title = "Paranoid Android (live)"
        a.tracks[0].title = ""
        let d = try MBParser.parseRelease(Data(Fixtures.lookup.utf8)).details
        let diff = MetadataDiff.make(album: a, details: d, cover: nil, genre: "art rock")
        func ch(_ f: MetadataDiff.Field) -> MetadataDiff.Change? { diff.changes.first { $0.id == f } }
        XCTAssertEqual(ch(.year)?.isSelected, true)                       // local empty -> checked
        XCTAssertEqual(ch(.trackTitle(a.tracks[0].id))?.isSelected, true)
        XCTAssertEqual(ch(.trackTitle(a.tracks[1].id))?.isSelected, false) // overwrite -> unchecked
        XCTAssertEqual(ch(.trackTitle(a.tracks[1].id))?.isOverwrite, true)
        XCTAssertEqual(ch(.genre)?.isSelected, false)
        XCTAssertEqual(ch(.mbids)?.isSelected, true)
        XCTAssertNil(ch(.albumTitle))                                      // identical -> no change
        var applied = diff
        applied.changes = applied.changes.map { var c = $0; c.isSelected = true; return c }
        let out = applied.apply(to: a)
        XCTAssertEqual(out.tracks[1].title, "Paranoid Android"); XCTAssertEqual(out.year, 1997)
        XCTAssertEqual(out.tracks[0].mbids.releaseID, d.id)
    }

    func testRealMusicBrainzFixtures() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let search = try MBParser.parseSearch(Data(contentsOf: dir.appendingPathComponent("real_search.json")))
        XCTAssertEqual(search[0].title, "OK Computer"); XCTAssertEqual(search[0].trackCount, 12)
        XCTAssertEqual(search[0].artist, "Radiohead"); XCTAssertEqual(search[0].year, 1997)
        let rel = try MBParser.parseRelease(Data(contentsOf: dir.appendingPathComponent("real_lookup.json")))
        XCTAssertEqual(rel.media.first?.tracks.count, 12)
        XCTAssertEqual(rel.media[0].tracks[0].title, "Airbag")
        XCTAssertNotNil(rel.media[0].tracks[0].duration)
        XCTAssertNotNil(rel.releaseGroupID)
        XCTAssertTrue(rel.genres.contains("alternative rock"))   // genres come from the release group
    }
}
