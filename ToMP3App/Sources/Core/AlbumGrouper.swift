import Foundation

/// Groups tracks into albums (SPECS F9).
struct AlbumGrouper: AlbumGrouping {
    init() {}

    private struct Entry {
        var meta: TrackMetadata
        var folder: URL        // album folder (disc folder resolved up)
        var discFromTitle: Int?
        var cleanAlbum: String
    }

    static func norm(_ s: String) -> String {
        let n = s.precomposedStringWithCanonicalMapping.folding(options: [.caseInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return n.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Strips "(Disc 2)", "[CD2]", "- CD 1", "(Disque 1)" suffixes.
    static func stripDisc(_ title: String) -> (String, Int?) {
        let pat = #"\s*[\(\[]\s*(?:cd|disc|disk|disque)\s*(\d+)\s*[\)\]]\s*$|\s+-\s*(?:cd|disc|disk|disque)\s*(\d+)\s*$"#
        guard let re = try? NSRegularExpression(pattern: pat, options: .caseInsensitive),
              let m = re.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)) else { return (title, nil) }
        let ns = title as NSString
        var disc: Int?
        for i in 1...2 where m.range(at: i).location != NSNotFound { disc = Int(ns.substring(with: m.range(at: i))) }
        return (ns.substring(to: m.range.location), disc)
    }

    static func albumFolder(of url: URL) -> URL {
        let dir = url.deletingLastPathComponent()
        return CoverResolver.isDiscFolder(dir.lastPathComponent) ? dir.deletingLastPathComponent() : dir
    }

    static func discFolderNumber(of url: URL) -> Int? {
        let name = url.deletingLastPathComponent().lastPathComponent
        guard CoverResolver.isDiscFolder(name) else { return nil }
        return Int(name.filter(\.isNumber))
    }

    private func majority<T: Hashable>(_ values: [T]) -> T? {
        var counts: [T: Int] = [:]
        for v in values { counts[v, default: 0] += 1 }
        guard let best = counts.values.max() else { return nil }
        return values.first { counts[$0] == best }
    }

    func group(_ items: [TrackMetadata]) -> [Album] {
        let entries: [Entry] = items.map { m in
            let (clean, d) = Self.stripDisc(m.track.album)
            return Entry(meta: m, folder: Self.albumFolder(of: m.track.sourceURL), discFromTitle: d, cleanAlbum: clean)
        }
        // 1. buckets by (norm album, folder); no album -> folder-only bucket
        var order: [String] = []
        var buckets: [String: [Entry]] = [:]
        for e in entries {
            let na = Self.norm(e.cleanAlbum)
            let key = na.isEmpty ? "\u{0}folder|" + e.folder.path : na + "|" + e.folder.path
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(e)
        }
        // 2. merge buckets with same album in different folders
        var groups: [[Entry]] = []
        var byAlbum: [String: [Int]] = [:]
        for key in order {
            let b = buckets[key]!
            let na = Self.norm(b[0].cleanAlbum)
            if na.isEmpty { groups.append(b); continue }
            var merged = false
            for gi in byAlbum[na] ?? [] {
                if compatible(groups[gi], b) { groups[gi].append(contentsOf: b); merged = true; break }
            }
            if !merged { groups.append(b); byAlbum[na, default: []].append(groups.count - 1) }
        }
        return groups.map(buildAlbum)
    }

    private func discTrack(_ e: Entry) -> String? {
        guard let n = e.meta.track.trackNumber else { return nil }
        return "\(e.meta.track.discNumber ?? e.discFromTitle ?? Self.discFolderNumber(of: e.meta.track.sourceURL) ?? 1)-\(n)"
    }

    private func compatible(_ a: [Entry], _ b: [Entry]) -> Bool {
        let aa = Set(a.map { Self.norm($0.meta.track.albumArtist) }.filter { !$0.isEmpty })
        let ba = Set(b.map { Self.norm($0.meta.track.albumArtist) }.filter { !$0.isEmpty })
        if !aa.isEmpty && !ba.isEmpty && aa.isDisjoint(with: ba) { return false }
        let ak = Set(a.compactMap(discTrack)), bk = Set(b.compactMap(discTrack))
        return ak.isDisjoint(with: bk)
    }

    private func buildAlbum(_ es: [Entry]) -> Album {
        let folder = es[0].folder
        var tracks: [Track] = []
        let ordered = es.sorted { $0.meta.track.sourceURL.path.localizedStandardCompare($1.meta.track.sourceURL.path) == .orderedAscending }

        let hasAlbumTag = ordered.contains { !$0.cleanAlbum.isEmpty }
        let title = majority(ordered.map(\.cleanAlbum).filter { !$0.isEmpty }) ?? folder.lastPathComponent
        let artists = ordered.map { $0.meta.track.artist }.filter { !$0.isEmpty }
        let albumArtists = ordered.map { $0.meta.track.albumArtist }.filter { !$0.isEmpty }

        // compilation detection
        var isComp = ordered.contains { $0.meta.track.isCompilation }
        var albumArtist = majority(albumArtists) ?? ""
        if albumArtist.isEmpty {
            let distinct = Set(artists)
            var counts: [String: Int] = [:]
            artists.forEach { counts[$0, default: 0] += 1 }
            let topShare = Double(counts.values.max() ?? 0) / Double(max(1, ordered.count))
            if isComp || (distinct.count >= 3 && topShare <= 0.5) {
                isComp = true; albumArtist = "Various Artists"
            } else {
                albumArtist = majority(artists) ?? ""
            }
        } else if Self.norm(albumArtist) == "various artists" {
            isComp = true
        }

        // disc & track numbering
        var discNumbers: [Int] = []
        for e in ordered {
            var t = e.meta.track
            t.discNumber = t.discNumber ?? e.discFromTitle ?? Self.discFolderNumber(of: t.sourceURL)
            discNumbers.append(t.discNumber ?? 1)
            tracks.append(t)
        }
        let discFolderCount = Set(ordered.compactMap { Self.discFolderNumber(of: $0.meta.track.sourceURL) }).count
        let discTotal = max(tracks.compactMap(\.discTotal).max() ?? 1, discNumbers.max() ?? 1, discFolderCount)
        var hadMissingNumbers = false
        // Number tracks lacking numbers, per disc
        for d in Set(discNumbers) {
            let idxs = tracks.indices.filter { (tracks[$0].discNumber ?? 1) == d }
            var next = (idxs.compactMap { tracks[$0].trackNumber }.max() ?? 0) + 1
            for i in idxs where tracks[i].trackNumber == nil {
                hadMissingNumbers = true
                if let m = tracks[i].sourceURL.deletingPathExtension().lastPathComponent
                    .range(of: #"^\d{1,3}"#, options: .regularExpression),
                   let n = Int(tracks[i].sourceURL.deletingPathExtension().lastPathComponent[m]) {
                    tracks[i].trackNumber = n
                } else { tracks[i].trackNumber = next; next += 1 }
            }
        }
        let years = ordered.compactMap { $0.meta.track.year }
        let genres = ordered.compactMap { $0.meta.track.genre }
        let year = majority(years)
        let genre = majority(genres)

        var warnings: [AlbumWarning] = []
        if !hasAlbumTag { warnings.append(.missingAlbumTitle) }
        if albumArtist.isEmpty { warnings.append(.missingArtist) }
        // gaps / duplicates / totals
        var dup = false, gaps = hadMissingNumbers
        for d in Set(tracks.map { $0.discNumber ?? 1 }) {
            let nums = tracks.filter { ($0.discNumber ?? 1) == d }.compactMap(\.trackNumber)
            if Set(nums).count != nums.count { dup = true }
            if let mx = nums.max(), Set(nums).count < max(mx, tracks.compactMap(\.trackTotal).max().map { $0 } ?? 0) { gaps = true }
        }
        if gaps { warnings.append(.missingTrackNumbers) }
        if dup { warnings.append(.duplicateTrackNumbers) }
        if Set(years).count > 1 || Set(albumArtists).count > 1 || Set(genres).count > 1 { warnings.append(.inconsistentAlbumTags) }

        // fill album-level values into tracks
        for i in tracks.indices {
            tracks[i].album = title
            tracks[i].albumArtist = albumArtist
            tracks[i].year = tracks[i].year ?? year
            tracks[i].genre = tracks[i].genre ?? genre
            tracks[i].isCompilation = isComp
            tracks[i].discNumber = tracks[i].discNumber ?? (discTotal > 1 ? 1 : nil)
            tracks[i].discTotal = discTotal > 1 || tracks[i].discTotal != nil ? discTotal : nil
            let d = tracks[i].discNumber ?? 1
            let onDisc = tracks.filter { ($0.discNumber ?? 1) == d }
            tracks[i].trackTotal = max(tracks[i].trackTotal ?? 0, onDisc.count, onDisc.compactMap(\.trackNumber).max() ?? 0)
        }
        tracks.sort { ($0.discNumber ?? 1, $0.trackNumber ?? 0) < ($1.discNumber ?? 1, $1.trackNumber ?? 0) }

        var album = Album(title: title, albumArtist: albumArtist, year: year, tracks: tracks, cover: nil,
                          warnings: [], isCompilation: isComp, sourceFolder: folder)
        let embedded = ordered.compactMap { $0.meta.embeddedCover }
        album.cover = CoverResolver().resolve(for: album, embedded: embedded, folder: folder)
        if let c = album.cover {
            if let (w, h) = CoverResolver.pixelSize(c.data), min(w, h) < 300 { warnings.append(.lowResolutionCover) }
        } else { warnings.append(.missingCover) }
        album.warnings = warnings
        return album
    }
}
