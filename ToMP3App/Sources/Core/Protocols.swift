import Foundation

// All protocols are Sendable. Implementations live in the file named in each comment.
// Core/*.swift = pure/IO logic without UI; Encoder/ = LAME + ID3; Online/ = network; UI/ = SwiftUI.

/// Implemented by: Core/FLACTagReader.swift (struct FLACTagReader)
/// Reads Vorbis comments, STREAMINFO duration and PICTURE block of a FLAC file.
protocol FLACTagReading: Sendable {
    func read(url: URL) throws -> TrackMetadata
}

/// Implemented by: Core/LibraryScanner.swift (struct LibraryScanner)
/// Recursively expands files/folders into FLAC file URLs (sorted, hidden files skipped).
protocol LibraryScanning: Sendable {
    func scan(_ urls: [URL]) async -> [URL]
}

/// Implemented by: Core/AlbumGrouper.swift (struct AlbumGrouper)
/// Groups tracks into albums (by tags, then by folder), computes warnings, sorts tracks.
protocol AlbumGrouping: Sendable {
    func group(_ items: [TrackMetadata]) -> [Album]
}

/// Implemented by: Core/CoverResolver.swift (struct CoverResolver)
/// Picks cover: embedded > folder (cover/folder/front.jpg|png) > nil. Also resizes per settings.
protocol CoverResolving: Sendable {
    func resolve(for album: Album, embedded: [CoverArt], folder: URL?) -> CoverArt?
    func resize(_ cover: CoverArt, to mode: CoverResize) -> CoverArt
}

/// Implemented by: Core/PathBuilder.swift (struct PathBuilder)
/// Resolves the output URL of a track from template + settings; sanitizes components; handles collisions.
protocol PathBuilding: Sendable {
    func outputURL(for track: Track, in album: Album?, settings: AppSettings) -> URL
    func validate(template: String) -> [String]   // error messages; empty = valid
}

/// Implemented by: Encoder/ID3Writer.swift (struct ID3Writer)
/// Builds the ID3v2 header (frames + APIC + padding) to prepend to the MP3 stream.
protocol ID3Writing: Sendable {
    func write(tags: Track, cover: CoverArt?, version: ID3Version) -> Data
}

/// Implemented by: Encoder/MP3Encoder.swift (final class MP3Encoder)
/// Decodes FLAC (AVAudioFile) and encodes with libmp3lame to dst (raw MP3, no ID3; caller prepends header).
/// progress: 0...1, may be called off the main thread. Throws CancellationError on cancel.
protocol MP3Encoding: Sendable {
    func encode(src: URL, dst: URL, quality: AudioQuality,
                progress: @escaping @Sendable (Double) -> Void) async throws
}

/// A release candidate returned by online search.
struct ReleaseCandidate: Identifiable, Sendable, Equatable {
    var id: String               // MusicBrainz release MBID
    var title: String
    var artist: String
    var year: Int?
    var trackCount: Int?
    var score: Int               // 0...100 from MB
}

/// Full release with tracklist.
struct ReleaseDetails: Sendable, Equatable {
    var id: String
    var releaseGroupID: String?
    var title: String
    var albumArtist: String
    var year: Int?
    var discTotal: Int
    var tracks: [ReleaseTrack]
}

struct ReleaseTrack: Sendable, Equatable {
    var disc: Int
    var number: Int
    var title: String
    var artist: String
    var recordingID: String?
    var duration: TimeInterval?
}

/// Implemented by: Online/MusicBrainzProvider.swift (final class MusicBrainzProvider; CAA for covers).
/// Must respect 1 req/s, User-Agent "ToMP3/1.0 (https://github.com/ClawClawOne/ToMP3)".
protocol OnlineMetadataProviding: Sendable {
    func searchCandidates(albumTitle: String, artist: String, trackCount: Int?) async throws -> [ReleaseCandidate]
    func lookupRelease(id: String) async throws -> ReleaseDetails
    func fetchCover(releaseID: String, releaseGroupID: String?) async throws -> CoverArt?
}

/// Implemented by: Online/MatchScorer.swift (struct MatchScorer)
/// Scores 0...1 how well a candidate matches a local album (title/artist similarity, track count, durations).
protocol MatchScoring: Sendable {
    func score(album: Album, candidate: ReleaseCandidate) -> Double
    func score(album: Album, details: ReleaseDetails) -> Double
}

// UI/* (AlbumLibrary @MainActor ObservableObject, ConversionQueue, SwiftUI views) implement no protocol; they consume the ones above.
