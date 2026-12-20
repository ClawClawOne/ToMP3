import Foundation

/// OnlineMetadataProviding: MusicBrainz (WS/2) + Cover Art Archive, with disk cache and offline detection.
final class MusicBrainzProvider: OnlineMetadataProviding, @unchecked Sendable {
    let mb: MusicBrainzClient
    let caa: CoverArtArchiveClient
    let cache: DiskCache
    let metadataTTL: TimeInterval
    let coverTTL: TimeInterval
    let checkReachability: Bool

    init(mb: MusicBrainzClient = MusicBrainzClient(),
         caa: CoverArtArchiveClient = CoverArtArchiveClient(),
         cache: DiskCache = DiskCache(),
         metadataTTL: TimeInterval = 7 * 86400,
         coverTTL: TimeInterval = 30 * 86400,
         checkReachability: Bool = true) {
        self.mb = mb; self.caa = caa; self.cache = cache
        self.metadataTTL = metadataTTL; self.coverTTL = coverTTL
        self.checkReachability = checkReachability
    }

    var isOnline: Bool { NetworkMonitor.shared.isOnline }

    private func ensureOnline() throws {
        if checkReachability && !NetworkMonitor.shared.isOnline { throw OnlineError.offline }
    }

    func searchCandidates(albumTitle: String, artist: String, trackCount: Int?) async throws -> [ReleaseCandidate] {
        let key = "search-\(MatchScorer.normalize(albumTitle))-\(MatchScorer.normalize(artist))-\(trackCount ?? 0)"
        if let data = cache.get(key, ttl: metadataTTL), let r = try? MBParser.parseSearch(data) {
            return r.map(\.candidate)
        }
        try ensureOnline()
        let (releases, raw) = try await mb.search(album: albumTitle, artist: artist, trackCount: trackCount)
        if !releases.isEmpty { cache.set(key, data: raw) }
        return releases.map(\.candidate)
    }

    /// Full release incl. status/country/genres (for MatchScorer extras and MetadataDiff).
    func lookupFull(id: String) async throws -> MBRelease {
        let key = "release-\(id)"
        if let data = cache.get(key, ttl: metadataTTL), let r = try? MBParser.parseRelease(data) { return r }
        try ensureOnline()
        let data = try await mb.lookupData(id: id)
        let r = try MBParser.parseRelease(data)
        cache.set(key, data: data)
        return r
    }

    func lookupRelease(id: String) async throws -> ReleaseDetails {
        try await lookupFull(id: id).details
    }

    func fetchCover(releaseID: String, releaseGroupID: String?) async throws -> CoverArt? {
        let key = "cover-\(releaseID)"
        if let data = cache.get(key, ttl: coverTTL) {
            if data.isEmpty { return nil }   // negative cache
            return CoverArt(data: data, mime: CoverArtArchiveClient.sniffMime(data) ?? "image/jpeg", source: .online)
        }
        try ensureOnline()
        let cover = try await caa.fetchFront(releaseID: releaseID, releaseGroupID: releaseGroupID)
        cache.set(key, data: cover?.data ?? Data())
        return cover
    }
}
