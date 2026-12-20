import Foundation
import ImageIO

/// Before/after per field (F19).
struct MetadataDiff: Sendable {
    enum Field: Hashable, Sendable {
        case cover, albumTitle, albumArtist, year, genre, trackTitle(UUID), mbids
    }
    struct Change: Identifiable, Sendable, Equatable {
        var id: Field
        var old: String?
        var new: String?
        var isOverwrite: Bool
        var isSelected: Bool
    }
    var changes: [Change]
    var newCover: CoverArt?
    var details: ReleaseDetails
    var genre: String?

    static func pixelWidth(_ cover: CoverArt?) -> Int? {
        guard let cover, let src = CGImageSourceCreateWithData(cover.data as CFData, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else { return nil }
        return p[kCGImagePropertyPixelWidth] as? Int
    }

    static func make(album: Album, details: ReleaseDetails, cover: CoverArt?, genre: String? = nil) -> MetadataDiff {
        var out: [Change] = []

        func text(_ field: Field, old: String?, new: String?, forceOff: Bool = false) {
            guard let new, !new.isEmpty, new != (old ?? "") else { return }
            let hasOld = !(old ?? "").isEmpty
            out.append(Change(id: field, old: hasOld ? old : nil, new: new, isOverwrite: hasOld,
                              isSelected: !hasOld && !forceOff))
        }

        // Cover
        if let cover {
            let oldW = pixelWidth(album.cover)
            let lowRes = (oldW ?? 0) < 300
            let hasOld = album.cover != nil
            out.append(Change(id: .cover,
                              old: hasOld ? "Pochette actuelle (\(oldW.map { "\($0) px" } ?? "?"))" : nil,
                              new: "Pochette en ligne (\(pixelWidth(cover).map { "\($0) px" } ?? "?"))",
                              isOverwrite: hasOld, isSelected: !hasOld || lowRes))
        }
        text(.albumTitle, old: album.title, new: details.title)
        text(.albumArtist, old: album.albumArtist, new: details.albumArtist)
        text(.year, old: album.year.map(String.init), new: details.year.map(String.init))
        // Genre: unchecked by default (F19)
        if let genre, !genre.isEmpty {
            let old = album.tracks.compactMap { $0.genre }.first
            if old != genre {
                out.append(Change(id: .genre, old: old, new: genre, isOverwrite: old != nil, isSelected: false))
            }
        }
        // Track titles, paired by (disc, number)
        var remote: [String: ReleaseTrack] = [:]
        for t in details.tracks { remote["\(t.disc)-\(t.number)"] = t }
        for (i, t) in album.tracks.enumerated() {
            let key = "\(t.discNumber ?? 1)-\(t.trackNumber ?? (i + 1))"
            if let r = remote[key] { text(.trackTitle(t.id), old: t.title, new: r.title) }
        }
        // MBIDs: checked
        let oldID = album.tracks.first?.mbids.releaseID
        if oldID != details.id {
            out.append(Change(id: .mbids, old: oldID, new: details.id, isOverwrite: oldID != nil, isSelected: true))
        }
        return MetadataDiff(changes: out, newCover: cover, details: details, genre: genre)
    }

    /// Applies selected changes to an album (pure). Returns the updated album.
    func apply(to album: Album) -> Album {
        var a = album
        var remote: [String: ReleaseTrack] = [:]
        for t in details.tracks { remote["\(t.disc)-\(t.number)"] = t }
        for c in changes where c.isSelected {
            switch c.id {
            case .cover: if let nc = newCover { a.cover = nc }
            case .albumTitle:
                a.title = details.title
                for i in a.tracks.indices { a.tracks[i].album = details.title }
            case .albumArtist:
                a.albumArtist = details.albumArtist
                for i in a.tracks.indices { a.tracks[i].albumArtist = details.albumArtist }
            case .year:
                a.year = details.year
                for i in a.tracks.indices { a.tracks[i].year = details.year }
            case .genre: for i in a.tracks.indices { a.tracks[i].genre = genre }
            case .trackTitle(let id):
                if let i = a.tracks.firstIndex(where: { $0.id == id }) {
                    let t = a.tracks[i]
                    if let r = remote["\(t.discNumber ?? 1)-\(t.trackNumber ?? (i + 1))"] {
                        a.tracks[i].title = r.title
                        a.tracks[i].mbids.recordingID = r.recordingID
                    }
                }
            case .mbids:
                for i in a.tracks.indices {
                    a.tracks[i].mbids.releaseID = details.id
                    a.tracks[i].mbids.releaseGroupID = details.releaseGroupID
                }
            }
        }
        return a
    }
}
