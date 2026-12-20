import Foundation

/// Pure scoring (F18). Internal scale 0...100; protocol methods return 0...1.
struct MatchScorer: MatchScoring {
    struct Config: Sendable {
        var autoSelectMin = 80.0
        var autoSelectGap = 15.0
        var weakBelow = 40.0
    }
    enum Criterion: String, Sendable { case trackCount, durations, titles, artistAlbum, bonus }
    struct Result: Sendable, Equatable {
        var total: Double
        var breakdown: [Criterion: Double]
        var penalties: [String]
    }
    struct Extras: Sendable {
        var luceneScore: Int?
        var status: String?
        var country: String?
        var localCountry: String?
        init(luceneScore: Int? = nil, status: String? = nil, country: String? = nil, localCountry: String? = nil) {
            self.luceneScore = luceneScore; self.status = status; self.country = country; self.localCountry = localCountry
        }
    }

    var config = Config()
    init(config: Config = Config()) { self.config = config }

    // MARK: Protocol

    func score(album: Album, candidate: ReleaseCandidate) -> Double {
        // Partial score from search data only (no tracklist).
        var s = 0.0
        let local = Self.expectedTrackCount(album)
        if let n = candidate.trackCount, local > 0 { s += n == local ? 30 : (abs(n - local) == 1 ? 10 : 0) } else { s += 15 }
        s += 15 // durations + titles unknown: neutral (15 + 10)
        s += 10
        s += Self.artistAlbumPoints(album: album, title: candidate.title, artist: candidate.artist, lucene: candidate.score)
        if let y = album.year, y == candidate.year { s += 2 }
        return min(max(s, 0), 100) / 100
    }

    func score(album: Album, details: ReleaseDetails) -> Double {
        evaluate(album: album, details: details, extras: Extras()).total / 100
    }

    // MARK: Full evaluation

    func evaluate(album: Album, details: ReleaseDetails, extras: Extras) -> Result {
        var b: [Criterion: Double] = [:]
        var penalties: [String] = []

        // Track count (30)
        let localPerDisc = Self.localPerDisc(album)
        var remotePerDisc: [Int: Int] = [:]
        for t in details.tracks { remotePerDisc[t.disc, default: 0] += 1 }
        let localTotal = Self.expectedTrackCount(album)
        let remoteTotal = details.tracks.count
        if localPerDisc == remotePerDisc || (localTotal == remoteTotal && localPerDisc.count <= 1 && remotePerDisc.count <= 1) {
            b[.trackCount] = 30
        } else if abs(localTotal - remoteTotal) == 1 { b[.trackCount] = 10 } else { b[.trackCount] = 0 }

        // Pairing by (disc, number)
        var remoteMap: [String: ReleaseTrack] = [:]
        for t in details.tracks { remoteMap["\(t.disc)-\(t.number)"] = t }
        var pairs: [(Track, ReleaseTrack)] = []
        for (i, t) in album.tracks.enumerated() {
            let key = "\(t.discNumber ?? 1)-\(t.trackNumber ?? (i + 1))"
            if let r = remoteMap[key] { pairs.append((t, r)) }
        }

        // Durations (30)
        var dur: [Double] = []
        for (l, r) in pairs {
            guard let rd = r.duration, rd > 0, l.duration > 0 else { continue }
            let d = abs(l.duration - rd)
            dur.append(d <= 2 ? 1 : (d <= 5 ? 0.5 : 0))
        }
        b[.durations] = dur.isEmpty ? 15 : 30 * dur.reduce(0, +) / Double(dur.count)

        // Titles (20)
        let sims = pairs.filter { !$0.0.title.isEmpty }.map { Self.similarity($0.0.title, $0.1.title) }
        b[.titles] = sims.isEmpty ? 10 : 20 * sims.reduce(0, +) / Double(sims.count)

        // Artist/album (15)
        b[.artistAlbum] = Self.artistAlbumPoints(album: album, title: details.title, artist: details.albumArtist,
                                                 lucene: extras.luceneScore)

        // Bonus (5)
        var bonus = 0.0
        if extras.status?.lowercased() == "official" { bonus += 2 }
        if let y = album.year, y == details.year { bonus += 2 }
        if let c = extras.country, c == "XW" || (extras.localCountry != nil && c == extras.localCountry) { bonus += 1 }
        b[.bonus] = bonus

        var total = b.values.reduce(0, +)

        // Penalties
        let mbVarious = Self.normalize(details.albumArtist) == "various artists"
        let localComp = album.isCompilation || Self.normalize(album.albumArtist) == "various artists"
        if mbVarious != localComp {
            total -= 10; penalties.append("compilation")
        }
        let mbT = details.title.lowercased(), lT = album.title.lowercased()
        for w in ["deluxe", "expanded", "remaster"] where mbT.contains(w) && !lT.contains(w) {
            total -= 5; penalties.append(w); break
        }
        return Result(total: min(max(total, 0), 100), breakdown: b, penalties: penalties)
    }

    /// Auto-selection rule (F18): best >= min and gap >= gap to 2nd. Returns index in `scores`.
    func autoSelect(_ scores: [Double]) -> Int? {
        let ranked = scores.enumerated().sorted { $0.element > $1.element }
        guard let best = ranked.first, best.element >= config.autoSelectMin else { return nil }
        if ranked.count > 1, best.element - ranked[1].element < config.autoSelectGap { return nil }
        return best.offset
    }

    // MARK: Helpers

    static func expectedTrackCount(_ album: Album) -> Int {
        let perDisc = localPerDisc(album)
        if perDisc.count <= 1, let tt = album.tracks.compactMap({ $0.trackTotal }).max(), tt > 0 { return tt }
        return album.tracks.count
    }

    static func localPerDisc(_ album: Album) -> [Int: Int] {
        var m: [Int: Int] = [:]
        for t in album.tracks { m[t.discNumber ?? 1, default: 0] += 1 }
        return m
    }

    static func artistAlbumPoints(album: Album, title: String, artist: String, lucene: Int?) -> Double {
        let l = lucene.map { 5.0 * Double($0) / 100 } ?? 2.5
        let artistLocal = album.albumArtist.isEmpty ? (album.tracks.first?.artist ?? "") : album.albumArtist
        return 6 * similarity(album.title, title) + 4 * similarity(artistLocal, artist) + l
    }

    static func normalize(_ s: String) -> String {
        var t = s.lowercased()
        t = t.replacingOccurrences(of: #"[\(\[]\s*(feat|ft|featuring)\b[^\)\]]*[\)\]]"#, with: " ", options: .regularExpression)
        t = t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        let kept = t.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(kept).split(separator: " ").joined(separator: " ")
    }

    static func similarity(_ a: String, _ b: String) -> Double {
        let x = Array(normalize(a)), y = Array(normalize(b))
        if x.isEmpty && y.isEmpty { return 1 }
        if x.isEmpty || y.isEmpty { return 0 }
        return 1 - Double(levenshtein(x, y)) / Double(max(x.count, y.count))
    }

    static func levenshtein(_ a: [Character], _ b: [Character]) -> Int {
        var prev = Array(0...b.count)
        for i in 1...a.count {
            var cur = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            prev = cur
        }
        return prev[b.count]
    }
}
