import Foundation

/// Builds an ID3v2.3 (UTF-16 BOM) or ID3v2.4 (UTF-8) tag with 1 KiB padding.
struct ID3Writer: ID3Writing {
    static let paddingSize = 1024
    init() {}

    func write(tags t: Track, cover: CoverArt?, version: ID3Version) -> Data {
        let v4 = version == .v24
        var frames = Data()

        func text(_ id: String, _ value: String?) {
            guard let v = value?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty else { return }
            frames.append(frame(id, Self.encodeText(v, v4: v4), v4: v4))
        }
        text("TIT2", t.title)
        text("TPE1", t.artist)
        text("TPE2", t.albumArtist)
        text("TALB", t.album)
        if let n = t.trackNumber {
            text("TRCK", t.trackTotal.map { "\(n)/\($0)" } ?? "\(n)")
        }
        if let d = t.discNumber {
            text("TPOS", t.discTotal.map { "\(d)/\($0)" } ?? "\(d)")
        }
        if let y = t.year, (1...9999).contains(y) {
            text(v4 ? "TDRC" : "TYER", String(format: "%04d", y))
        }
        text("TCON", t.genre)
        if t.isCompilation { text("TCMP", "1") }

        func txxx(_ desc: String, _ value: String?) {
            guard let value, !value.isEmpty else { return }
            var body = Data([v4 ? 3 : 1])
            body.append(Self.rawText(desc, v4: v4, terminate: true))
            body.append(Self.rawText(value, v4: v4, terminate: false))
            frames.append(frame("TXXX", body, v4: v4))
        }
        txxx("MusicBrainz Album Id", t.mbids.releaseID)
        txxx("MusicBrainz Release Group Id", t.mbids.releaseGroupID)
        txxx("MusicBrainz Artist Id", t.mbids.artistID)
        if let rid = t.mbids.recordingID, !rid.isEmpty {
            var body = Data("http://musicbrainz.org".utf8)
            body.append(0)
            body.append(Data(rid.utf8))
            frames.append(frame("UFID", body, v4: v4))
        }
        if let c = cover, !c.data.isEmpty {
            var body = Data([0])                     // Latin-1 for mime + empty description
            body.append(Data(c.mime.utf8)); body.append(0)
            body.append(3)                           // front cover
            body.append(0)                           // empty description
            body.append(c.data)
            frames.append(frame("APIC", body, v4: v4))
        }

        var out = Data("ID3".utf8)
        out.append(contentsOf: [v4 ? 4 : 3, 0, 0])
        out.append(Self.synchsafe(frames.count + Self.paddingSize))
        out.append(frames)
        out.append(Data(count: Self.paddingSize))
        return out
    }

    // MARK: helpers

    private func frame(_ id: String, _ body: Data, v4: Bool) -> Data {
        var d = Data(id.utf8)
        d.append(v4 ? Self.synchsafe(body.count) : Self.be32(body.count))
        d.append(contentsOf: [0, 0])
        d.append(body)
        return d
    }

    /// Encoding byte + payload for a text frame.
    static func encodeText(_ s: String, v4: Bool) -> Data {
        var d = Data([v4 ? 3 : 1])
        d.append(rawText(s, v4: v4, terminate: false))
        return d
    }

    static func rawText(_ s: String, v4: Bool, terminate: Bool) -> Data {
        var d = Data()
        if v4 {
            d.append(Data(s.utf8))
            if terminate { d.append(0) }
        } else {
            d.append(contentsOf: [0xFF, 0xFE])
            for u in s.utf16 { d.append(UInt8(u & 0xFF)); d.append(UInt8(u >> 8)) }
            if terminate { d.append(contentsOf: [0, 0]) }
        }
        return d
    }

    static func synchsafe(_ n: Int) -> Data {
        Data([UInt8((n >> 21) & 0x7F), UInt8((n >> 14) & 0x7F), UInt8((n >> 7) & 0x7F), UInt8(n & 0x7F)])
    }

    static func be32(_ n: Int) -> Data {
        Data([UInt8((n >> 24) & 0xFF), UInt8((n >> 16) & 0xFF), UInt8((n >> 8) & 0xFF), UInt8(n & 0xFF)])
    }
}
