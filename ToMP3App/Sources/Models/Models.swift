import Foundation

// MARK: - Quality

enum QualityPreset: String, Codable, Sendable, CaseIterable {
    case standard   // VBR V4 (~165 kbps)
    case high       // VBR V2 (~190 kbps)
    case max        // CBR 320
    case custom
}

enum EncodingMode: String, Codable, Sendable { case vbr, cbr }

struct AudioQuality: Codable, Sendable, Equatable {
    var preset: QualityPreset = .high
    /// LAME VBR level 0 (best) ... 9 (smallest). Used when mode == .vbr.
    var vbrLevel: Int = 2
    /// Used when mode == .cbr. Valid: 96,112,128,160,192,224,256,320.
    var cbrKbps: Int = 320
    var mode: EncodingMode = .vbr

    static let standard = AudioQuality(preset: .standard, vbrLevel: 4, cbrKbps: 192, mode: .vbr)
    static let high = AudioQuality(preset: .high, vbrLevel: 2, cbrKbps: 256, mode: .vbr)
    static let max = AudioQuality(preset: .max, vbrLevel: 0, cbrKbps: 320, mode: .cbr)

    static func from(preset: QualityPreset) -> AudioQuality {
        switch preset {
        case .standard: return .standard
        case .high: return .high
        case .max: return .max
        case .custom: return AudioQuality(preset: .custom)
        }
    }
}

// MARK: - Cover

struct CoverArt: Codable, Sendable, Equatable {
    enum Source: String, Codable, Sendable { case embedded, folder, online, manual }
    var data: Data
    var mime: String            // image/jpeg | image/png
    var source: Source
}

// MARK: - Track

enum TrackStatus: Codable, Sendable, Equatable {
    case pending
    case converting(progress: Double)
    case done
    case skipped
    case failed(String)
}

struct MusicBrainzIDs: Codable, Sendable, Equatable {
    var releaseID: String?
    var releaseGroupID: String?
    var recordingID: String?
    var artistID: String?
}

struct Track: Identifiable, Codable, Sendable, Equatable {
    var id: UUID = UUID()
    var sourceURL: URL
    var title: String = ""
    var artist: String = ""
    var album: String = ""
    var albumArtist: String = ""
    var year: Int?
    var trackNumber: Int?
    var trackTotal: Int?
    var discNumber: Int?
    var discTotal: Int?
    var genre: String?
    var duration: TimeInterval = 0
    var isCompilation: Bool = false
    var mbids: MusicBrainzIDs = MusicBrainzIDs()
    var includeInConversion: Bool = true
    var status: TrackStatus = .pending
}

/// Result of reading one FLAC file: tags + optional embedded cover.
struct TrackMetadata: Sendable, Equatable {
    var track: Track
    var embeddedCover: CoverArt?
}

// MARK: - Album

enum AlbumWarning: String, Codable, Sendable, Equatable {
    case missingCover
    case missingTrackNumbers
    case duplicateTrackNumbers
    case missingAlbumTitle
    case missingArtist
    case inconsistentAlbumTags
    case lowResolutionCover
}

struct Album: Identifiable, Codable, Sendable, Equatable {
    var id: UUID = UUID()
    var title: String
    var albumArtist: String
    var year: Int?
    var tracks: [Track]
    var cover: CoverArt?
    var warnings: [AlbumWarning] = []
    var isCompilation: Bool = false
    var sourceFolder: URL?
}

// MARK: - Output

/// Template with tokens, relative to output root. See SPECS.md F12.
/// Tokens: {albumartist} {artist} {album} {year} {genre} {title} {track} {track:02} {disc} {disc?} {disctotal} {tracktotal}; [...] optional group.
struct OutputTemplate: Codable, Sendable, Equatable {
    var album: String = "{albumartist}/{album}[ ({year})]/[{disc?}-]{track:02} - {title}"
    var compilation: String = "{albumartist}/{album}[ ({year})]/[{disc?}-]{track:02} - {artist} - {title}"
    var single: String = "{artist}/{title}"
    static let `default` = OutputTemplate()
}

enum ID3Version: String, Codable, Sendable, CaseIterable {
    case v23    // ID3v2.3, UTF-16 (default)
    case v24    // ID3v2.4, UTF-8
}

enum ConversionJobStatus: Codable, Sendable, Equatable {
    case idle
    case running(done: Int, total: Int)
    case finished(succeeded: Int, failed: Int, skipped: Int)
    case cancelled
}

enum OutputDirMode: String, Codable, Sendable { case sameFolder, custom }

enum CoverResize: Codable, Sendable, Equatable, Hashable {
    case original
    case maxPixels(Int)     // default 1000
}

struct AppSettings: Codable, Sendable, Equatable {
    var quality: AudioQuality = .high
    var outputDirMode: OutputDirMode = .custom
    var customOutputDir: URL?
    var template: OutputTemplate = .default
    var id3Version: ID3Version = .v23
    var coverResize: CoverResize = .maxPixels(1000)
    var copyCoverToFolder: Bool = true
    var onlineEnabled: Bool = true
    var overwriteExisting: Bool = false
    /// Optional so settings saved by older versions still decode. nil = false.
    var corruptionPolicy: CorruptionPolicy? = nil
}

enum CorruptionPolicy: String, Codable, Sendable, CaseIterable {
    case fail      // refuse the file
    case cut       // drop corrupted passages and join the remaining parts
    case silence   // replace corrupted passages with silence
}
