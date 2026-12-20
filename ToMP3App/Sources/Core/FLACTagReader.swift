import Foundation

enum FLACReadError: Error, LocalizedError, Equatable {
    case notFLAC
    case truncated
    var errorDescription: String? { "Fichier FLAC illisible ou corrompu." }
}

/// Pure-Swift FLAC metadata parser (STREAMINFO, VORBIS_COMMENT, PICTURE).
struct FLACTagReader: FLACTagReading {
    init() {}

    func read(url: URL) throws -> TrackMetadata {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        return try parse(data: data, url: url)
    }

    func parse(data: Data, url: URL) throws -> TrackMetadata {
        let bytes = [UInt8](data.prefix(min(data.count, 64 * 1024 * 1024)))
        guard bytes.count >= 4, bytes[0] == 0x66, bytes[1] == 0x4C, bytes[2] == 0x61, bytes[3] == 0x43 else {
            throw FLACReadError.notFLAC
        }
        var pos = 4
        var duration: TimeInterval = 0
        var comments: [(String, String)] = []
        var pictures: [(type: Int, mime: String, data: Data)] = []
        var last = false
        var sawStreamInfo = false

        while !last {
            guard pos + 4 <= bytes.count else { throw FLACReadError.truncated }
            let header = bytes[pos]
            last = (header & 0x80) != 0
            let type = Int(header & 0x7F)
            let len = (Int(bytes[pos + 1]) << 16) | (Int(bytes[pos + 2]) << 8) | Int(bytes[pos + 3])
            pos += 4
            guard pos + len <= bytes.count else { throw FLACReadError.truncated }
            let block = bytes[pos..<(pos + len)]
            switch type {
            case 0:
                if len >= 18 {
                    let b = Array(block)
                    let rate = (Int(b[10]) << 12) | (Int(b[11]) << 4) | (Int(b[12]) >> 4)
                    let total = (UInt64(b[13] & 0x0F) << 32) | (UInt64(b[14]) << 24) | (UInt64(b[15]) << 16) | (UInt64(b[16]) << 8) | UInt64(b[17])
                    if rate > 0 { duration = Double(total) / Double(rate) }
                    sawStreamInfo = true
                }
            case 4:
                comments.append(contentsOf: Self.parseVorbis(Array(block)))
            case 6:
                if let p = Self.parsePicture(Array(block)) { pictures.append(p) }
            default: break
            }
            pos += len
        }
        guard sawStreamInfo else { throw FLACReadError.truncated }

        var track = Self.map(comments: comments, url: url)
        track.duration = duration
        return TrackMetadata(track: track, embeddedCover: Self.pickCover(pictures))
    }

    // MARK: Vorbis

    static func parseVorbis(_ b: [UInt8]) -> [(String, String)] {
        var pos = 0
        func u32() -> Int? {
            guard pos + 4 <= b.count else { return nil }
            let v = Int(b[pos]) | Int(b[pos + 1]) << 8 | Int(b[pos + 2]) << 16 | Int(b[pos + 3]) << 24
            pos += 4
            return v
        }
        guard let vlen = u32(), pos + vlen <= b.count else { return [] }
        pos += vlen
        guard let count = u32() else { return [] }
        var out: [(String, String)] = []
        for _ in 0..<count {
            guard let l = u32(), l >= 0, pos + l <= b.count else { break }
            let s = String(decoding: b[pos..<(pos + l)], as: UTF8.self)
            pos += l
            guard let eq = s.firstIndex(of: "=") else { continue }
            let key = s[s.startIndex..<eq].uppercased()
            let value = String(s[s.index(after: eq)...])
            out.append((key, value))
        }
        return out
    }

    static func parsePicture(_ b: [UInt8]) -> (type: Int, mime: String, data: Data)? {
        var pos = 0
        func u32() -> Int? {
            guard pos + 4 <= b.count else { return nil }
            let v = Int(b[pos]) << 24 | Int(b[pos + 1]) << 16 | Int(b[pos + 2]) << 8 | Int(b[pos + 3])
            pos += 4
            return v
        }
        guard let type = u32(), let ml = u32(), pos + ml <= b.count else { return nil }
        var mime = String(decoding: b[pos..<(pos + ml)], as: UTF8.self).lowercased()
        pos += ml
        guard let dl = u32(), pos + dl <= b.count else { return nil }
        pos += dl
        guard u32() != nil, u32() != nil, u32() != nil, u32() != nil, let size = u32(),
              size > 0, pos + size <= b.count else { return nil }
        let img = Data(b[pos..<(pos + size)])
        if mime == "-->" { return nil }
        if mime == "image/jpg" { mime = "image/jpeg" }
        if mime.isEmpty || !mime.hasPrefix("image/") {
            mime = img.starts(with: [0x89, 0x50, 0x4E, 0x47]) ? "image/png" : "image/jpeg"
        }
        return (type, mime, img)
    }

    static func pickCover(_ pics: [(type: Int, mime: String, data: Data)]) -> CoverArt? {
        let chosen = pics.first(where: { $0.type == 3 }) ?? pics.first(where: { $0.type == 0 }) ?? pics.first
        guard let c = chosen else { return nil }
        return CoverArt(data: c.data, mime: c.mime, source: .embedded)
    }

    // MARK: Mapping

    static func map(comments: [(String, String)], url: URL) -> Track {
        func all(_ keys: String...) -> [String] {
            comments.filter { keys.contains($0.0) }.map { $0.1.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        func first(_ keys: String...) -> String? {
            for k in keys { if let v = comments.first(where: { $0.0 == k })?.1.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty { return v } }
            return nil
        }
        func parsePair(_ s: String?) -> (Int?, Int?) {
            guard let s else { return (nil, nil) }
            let parts = s.split(separator: "/", maxSplits: 1).map { Int($0.trimmingCharacters(in: .whitespaces)) }
            return (parts.first ?? nil, parts.count > 1 ? parts[1] : nil)
        }
        var t = Track(sourceURL: url)
        t.title = first("TITLE") ?? fallbackTitle(url)
        t.artist = all("ARTIST").joined(separator: " / ")
        t.album = first("ALBUM") ?? ""
        t.albumArtist = first("ALBUMARTIST", "ALBUM ARTIST") ?? ""
        if let d = first("DATE", "YEAR", "ORIGINALDATE") {
            let digits = d.prefix(4)
            if digits.count == 4, let y = Int(digits), y > 0 { t.year = y }
        }
        let (tn, tt) = parsePair(first("TRACKNUMBER"))
        t.trackNumber = tn
        t.trackTotal = tt ?? first("TRACKTOTAL", "TOTALTRACKS", "TRACKSTOTAL").flatMap { Int($0) }
        let (dn, dt) = parsePair(first("DISCNUMBER"))
        t.discNumber = dn
        t.discTotal = dt ?? first("DISCTOTAL", "TOTALDISCS", "DISCSTOTAL").flatMap { Int($0) }
        t.genre = all("GENRE").joined(separator: " / ").nilIfEmpty
        t.isCompilation = first("COMPILATION") == "1"
        t.mbids = MusicBrainzIDs(
            releaseID: first("MUSICBRAINZ_ALBUMID"),
            releaseGroupID: first("MUSICBRAINZ_RELEASEGROUPID"),
            recordingID: first("MUSICBRAINZ_TRACKID"),
            artistID: first("MUSICBRAINZ_ARTISTID"))
        return t
    }

    /// Filename without extension and without leading track number.
    static func fallbackTitle(_ url: URL) -> String {
        var name = url.deletingPathExtension().lastPathComponent
        if let r = name.range(of: #"^\s*\d{1,3}\s*[-._)]*\s*"#, options: .regularExpression), r.upperBound < name.endIndex {
            name.removeSubrange(r)
        }
        return name
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
