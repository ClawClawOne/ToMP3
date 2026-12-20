import XCTest
import ImageIO
import UniformTypeIdentifiers
@testable import ToMP3

enum CoreFixtures {
    static func tmpDir() -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("ToMP3Tests-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func png(size: Int) -> Data {
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        let out = NSMutableData()
        let d = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(d, ctx.makeImage()!, nil)
        CGImageDestinationFinalize(d)
        return out as Data
    }

    static func be32(_ n: Int) -> [UInt8] { [UInt8(n >> 24 & 255), UInt8(n >> 16 & 255), UInt8(n >> 8 & 255), UInt8(n & 255)] }
    static func le32(_ n: Int) -> [UInt8] { [UInt8(n & 255), UInt8(n >> 8 & 255), UInt8(n >> 16 & 255), UInt8(n >> 24 & 255)] }
    static func blockHeader(last: Bool, type: Int, len: Int) -> [UInt8] {
        [UInt8((last ? 0x80 : 0) | type), UInt8(len >> 16 & 255), UInt8(len >> 8 & 255), UInt8(len & 255)]
    }

    /// Minimal FLAC: fLaC + STREAMINFO(44100 Hz, `seconds`) + VORBIS_COMMENT + optional PICTURE.
    static func flac(comments: [String], picture: (type: Int, mime: String, data: Data)? = nil, seconds: Int = 10) -> Data {
        var d = Data("fLaC".utf8)
        var si = [UInt8](repeating: 0, count: 34)
        let rate = 44100, total = rate * seconds
        si[10] = UInt8(rate >> 12 & 255); si[11] = UInt8(rate >> 4 & 255)
        si[12] = UInt8((rate & 0xF) << 4) | 0x02 << 1   // 2 channels -> bits, 16bps high bit 0
        si[13] = UInt8(total >> 32 & 0x0F) | 0xF0
        si[14] = UInt8(total >> 24 & 255); si[15] = UInt8(total >> 16 & 255); si[16] = UInt8(total >> 8 & 255); si[17] = UInt8(total & 255)
        d.append(contentsOf: blockHeader(last: false, type: 0, len: 34)); d.append(contentsOf: si)
        var vc = [UInt8]()
        let vendor = Array("test".utf8)
        vc += le32(vendor.count) + vendor + le32(comments.count)
        for c in comments { let b = Array(c.utf8); vc += le32(b.count) + b }
        d.append(contentsOf: blockHeader(last: picture == nil, type: 4, len: vc.count)); d.append(contentsOf: vc)
        if let p = picture {
            var pb = [UInt8]()
            let m = Array(p.mime.utf8)
            pb += be32(p.type) + be32(m.count) + m + be32(0) + be32(10) + be32(10) + be32(24) + be32(0) + be32(p.data.count) + [UInt8](p.data)
            d.append(contentsOf: blockHeader(last: true, type: 6, len: pb.count)); d.append(contentsOf: pb)
        }
        d.append(contentsOf: [0xFF, 0xF8, 0, 0]) // fake audio
        return d
    }

    @discardableResult
    static func write(_ comments: [String], to url: URL, picture: (type: Int, mime: String, data: Data)? = nil) -> URL {
        try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! flac(comments: comments, picture: picture).write(to: url)
        return url
    }
}

final class FLACTagReaderTests: XCTestCase {
    func testReadsTagsDurationAndCover() throws {
        let dir = CoreFixtures.tmpDir()
        let img = CoreFixtures.png(size: 20)
        let url = CoreFixtures.write(["TITLE=Héllo", "artist=Foo", "ARTIST=Bar", "ALBUM=Disc", "ALBUMARTIST=Baz",
                                  "TRACKNUMBER=3/12", "DISCNUMBER=1/2", "DATE=2019-05-17", "COMPILATION=1",
                                  "MUSICBRAINZ_ALBUMID=abc"], to: dir.appendingPathComponent("x.flac"),
                                 picture: (3, "image/png", img))
        let m = try FLACTagReader().read(url: url)
        XCTAssertEqual(m.track.title, "Héllo")
        XCTAssertEqual(m.track.artist, "Foo / Bar")
        XCTAssertEqual(m.track.albumArtist, "Baz")
        XCTAssertEqual(m.track.trackNumber, 3); XCTAssertEqual(m.track.trackTotal, 12)
        XCTAssertEqual(m.track.discNumber, 1); XCTAssertEqual(m.track.discTotal, 2)
        XCTAssertEqual(m.track.year, 2019)
        XCTAssertTrue(m.track.isCompilation)
        XCTAssertEqual(m.track.mbids.releaseID, "abc")
        XCTAssertEqual(m.track.duration, 10, accuracy: 0.01)
        XCTAssertEqual(m.embeddedCover?.data, img)
        XCTAssertEqual(m.embeddedCover?.mime, "image/png")
    }

    func testFallbackTitleAndTotals() throws {
        let dir = CoreFixtures.tmpDir()
        let url = CoreFixtures.write(["TRACKNUMBER=03", "TOTALTRACKS=9"], to: dir.appendingPathComponent("03 - Song Name.flac"))
        let m = try FLACTagReader().read(url: url)
        XCTAssertEqual(m.track.title, "Song Name")
        XCTAssertEqual(m.track.trackNumber, 3); XCTAssertEqual(m.track.trackTotal, 9)
        XCTAssertNil(m.embeddedCover)
    }

    func testCoverTypePreference() {
        let pics: [(type: Int, mime: String, data: Data)] = [(0, "image/jpeg", Data([1])), (3, "image/png", Data([2])), (4, "image/png", Data([3]))]
        XCTAssertEqual(FLACTagReader.pickCover(pics)?.data, Data([2]))
        XCTAssertEqual(FLACTagReader.pickCover(Array(pics.dropFirst(2)))?.data, Data([3]))
    }

    func testRejectsNonFLAC() {
        XCTAssertThrowsError(try FLACTagReader().parse(data: Data("nope".utf8), url: URL(fileURLWithPath: "/a.flac")))
        XCTAssertThrowsError(try FLACTagReader().parse(data: Data("fLaC".utf8), url: URL(fileURLWithPath: "/a.flac")))
    }
}

final class LibraryScannerTests: XCTestCase {
    func testScan() async {
        let d = CoreFixtures.tmpDir()
        CoreFixtures.write(["A=b"], to: d.appendingPathComponent("a/10.FLAC"))
        CoreFixtures.write(["A=b"], to: d.appendingPathComponent("a/2.flac"))
        CoreFixtures.write(["A=b"], to: d.appendingPathComponent("a/._2.flac"))
        CoreFixtures.write(["A=b"], to: d.appendingPathComponent("a/.hidden.flac"))
        try! Data().write(to: d.appendingPathComponent("a/x.mp3"))
        let r = await LibraryScanner().scan([d, d.appendingPathComponent("a/2.flac")])
        XCTAssertEqual(r.map(\.lastPathComponent), ["2.flac", "10.FLAC"])
    }
}

final class AlbumGrouperTests: XCTestCase {
    func meta(_ path: URL, _ tags: [String]) throws -> TrackMetadata {
        CoreFixtures.write(tags, to: path)
        return try FLACTagReader().read(url: path)
    }

    func testGroupsAndMergesDiscs() throws {
        let d = CoreFixtures.tmpDir().appendingPathComponent("Artist - Album")
        var items: [TrackMetadata] = []
        items.append(try meta(d.appendingPathComponent("CD1/01.flac"), ["ALBUM=Album (Disc 1)", "ARTIST=A", "ALBUMARTIST=A", "TITLE=One", "TRACKNUMBER=1", "DATE=2020"]))
        items.append(try meta(d.appendingPathComponent("CD1/02.flac"), ["ALBUM=Album (Disc 1)", "ARTIST=A", "ALBUMARTIST=A", "TITLE=Two", "TRACKNUMBER=2", "DATE=2020"]))
        items.append(try meta(d.appendingPathComponent("CD2/01.flac"), ["ALBUM=Album (Disc 2)", "ARTIST=A", "ALBUMARTIST=A", "TITLE=Three", "TRACKNUMBER=1", "DATE=2020"]))
        let albums = AlbumGrouper().group(items)
        XCTAssertEqual(albums.count, 1)
        let a = albums[0]
        XCTAssertEqual(a.title, "Album")
        XCTAssertEqual(a.tracks.count, 3)
        XCTAssertEqual(a.tracks.map { $0.discNumber }, [1, 1, 2])
        XCTAssertEqual(a.tracks[0].discTotal, 2)
        XCTAssertEqual(a.year, 2020)
        XCTAssertTrue(a.warnings.contains(.missingCover))
        XCTAssertFalse(a.warnings.contains(.missingTrackNumbers))
    }

    func testMissingTracksAndCompilation() throws {
        let d = CoreFixtures.tmpDir().appendingPathComponent("Mix")
        let items = [
            try meta(d.appendingPathComponent("a.flac"), ["ALBUM=Mix", "ARTIST=X", "TITLE=a", "TRACKNUMBER=1/4"]),
            try meta(d.appendingPathComponent("b.flac"), ["ALBUM=Mix", "ARTIST=Y", "TITLE=b", "TRACKNUMBER=2"]),
            try meta(d.appendingPathComponent("c.flac"), ["ALBUM=Mix", "ARTIST=Z", "TITLE=c", "TRACKNUMBER=4"]),
        ]
        let a = AlbumGrouper().group(items)[0]
        XCTAssertTrue(a.isCompilation)
        XCTAssertEqual(a.albumArtist, "Various Artists")
        XCTAssertTrue(a.warnings.contains(.missingTrackNumbers))
    }

    func testNoAlbumTagUsesFolderAndSameNameDifferentFoldersWithConflictStaySeparate() throws {
        let r = CoreFixtures.tmpDir()
        let x = try meta(r.appendingPathComponent("F1/01.flac"), ["TITLE=t", "ARTIST=A"])
        let a = AlbumGrouper().group([x])[0]
        XCTAssertEqual(a.title, "F1")
        XCTAssertTrue(a.warnings.contains(.missingAlbumTitle))
        let i1 = try meta(r.appendingPathComponent("E1/01.flac"), ["ALBUM=Z", "ARTIST=A", "TRACKNUMBER=1"])
        let i2 = try meta(r.appendingPathComponent("E2/01.flac"), ["ALBUM=Z", "ARTIST=A", "TRACKNUMBER=1"])
        XCTAssertEqual(AlbumGrouper().group([i1, i2]).count, 2)
    }

    func testFolderCover() throws {
        let d = CoreFixtures.tmpDir().appendingPathComponent("Alb")
        let m = try meta(d.appendingPathComponent("01.flac"), ["ALBUM=Alb", "ARTIST=A", "TRACKNUMBER=1"])
        try CoreFixtures.png(size: 400).write(to: d.appendingPathComponent("Cover.PNG"))
        let a = AlbumGrouper().group([m])[0]
        XCTAssertEqual(a.cover?.source, .folder)
        XCTAssertFalse(a.warnings.contains(.missingCover))
    }
}

final class CoverTests: XCTestCase {
    func testResize() throws {
        let big = CoverArt(data: CoreFixtures.png(size: 2000), mime: "image/png", source: .embedded)
        let r = CoverResolver().resize(big, to: .maxPixels(1000))
        XCTAssertEqual(r.mime, "image/jpeg")
        let (w, h) = try XCTUnwrap(CoverResolver.pixelSize(r.data))
        XCTAssertEqual(max(w, h), 1000)
        let small = CoverArt(data: CoreFixtures.png(size: 100), mime: "image/png", source: .embedded)
        XCTAssertEqual(CoverResolver().resize(small, to: .maxPixels(1000)), small)
        XCTAssertEqual(CoverResolver().resize(big, to: .original), big)
    }
}

final class PathBuilderTests: XCTestCase {
    func track(_ title: String = "Intro", n: Int = 1, disc: Int? = nil, artist: String = "AC/DC", album: String = "Back: In Black?") -> Track {
        var t = Track(sourceURL: URL(fileURLWithPath: "/src/\(n).flac"))
        t.title = title; t.trackNumber = n; t.artist = artist; t.albumArtist = artist; t.album = album; t.year = 1980; t.discNumber = disc
        return t
    }
    var settings: AppSettings {
        var s = AppSettings(); s.customOutputDir = URL(fileURLWithPath: "/out"); return s
    }

    func testAlbumPath() {
        let t = track()
        let a = Album(title: t.album, albumArtist: t.albumArtist, year: 1980, tracks: [t])
        XCTAssertEqual(PathBuilder().outputURL(for: t, in: a, settings: settings).path, "/out/AC-DC/Back - In Black (1980)/01 - Intro.mp3")
    }

    func testMultiDiscAndNoYear() {
        var t = track(disc: 2); t.year = nil
        var t1 = track(n: 2, disc: 1); t1.year = nil
        let a = Album(title: t.album, albumArtist: "AC/DC", year: nil, tracks: [t, t1])
        XCTAssertEqual(PathBuilder().outputURL(for: t, in: a, settings: settings).path, "/out/AC-DC/Back - In Black/2-01 - Intro.mp3")
    }

    func testCompilationAndSingle() {
        var t = track(); t.isCompilation = true
        let a = Album(title: "Mix", albumArtist: "Various Artists", year: nil, tracks: [t], isCompilation: true)
        XCTAssertEqual(PathBuilder().outputURL(for: t, in: a, settings: settings).lastPathComponent, "01 - AC-DC - Intro.mp3")
        XCTAssertEqual(PathBuilder().outputURL(for: t, in: nil, settings: settings).path, "/out/AC-DC/Intro.mp3")
    }

    func testSameFolder() {
        var s = settings; s.outputDirMode = .sameFolder
        XCTAssertEqual(PathBuilder().outputURL(for: track(), in: nil, settings: s).path, "/src/1.mp3")
    }

    func testValidate() {
        let p = PathBuilder()
        XCTAssertTrue(p.validate(template: OutputTemplate.default.album).isEmpty)
        XCTAssertFalse(p.validate(template: "{foo}/{title}").isEmpty)
        XCTAssertFalse(p.validate(template: "[{title}").isEmpty)
        XCTAssertFalse(p.validate(template: "{album}").isEmpty)
    }

    func testSanitize() {
        XCTAssertEqual(PathBuilder.sanitize("AC/DC: Back In Black?"), "AC-DC - Back In Black")
        XCTAssertEqual(PathBuilder.sanitize("  ..a   b.. "), "a b")
        XCTAssertEqual(PathBuilder.sanitize("CON"), "CON_")
        XCTAssertEqual(PathBuilder.sanitize(String(repeating: "é", count: 300)).count, 200)
    }

    func testCollisions() {
        let t1 = track("Same", n: 1), t2 = track("Same", n: 1)
        var t2b = t2; t2b.id = UUID()
        let a = Album(title: t1.album, albumArtist: "AC/DC", year: 1980, tracks: [t1])
        let b = Album(title: t1.album, albumArtist: "AC/DC", year: 1980, tracks: [t2b])
        let m = PathBuilder().outputURLs(for: [a, b], settings: settings)
        XCTAssertEqual(m[t1.id]?.path, "/out/AC-DC/Back - In Black (1980)/01 - Same.mp3")
        XCTAssertEqual(m[t2b.id]?.path, "/out/AC-DC/Back - In Black (1980) (2)/01 - Same.mp3")
        var t3 = t1; t3.id = UUID()
        let c = Album(title: t1.album, albumArtist: "AC/DC", year: 1980, tracks: [t1, t3])
        let m2 = PathBuilder().outputURLs(for: [c], settings: settings)
        XCTAssertEqual(m2[t3.id]?.lastPathComponent, "01 - Same 2.mp3")
    }
}

final class ID3WriterTests: XCTestCase {
    func sample() -> Track {
        var t = Track(sourceURL: URL(fileURLWithPath: "/a.flac"))
        t.title = "Té"; t.artist = "Art"; t.album = "Alb"; t.albumArtist = "AA"; t.year = 2019
        t.trackNumber = 3; t.trackTotal = 12; t.discNumber = 1; t.discTotal = 2; t.genre = "Rock"; t.isCompilation = true
        t.mbids = MusicBrainzIDs(releaseID: "R", releaseGroupID: nil, recordingID: "REC", artistID: nil)
        return t
    }
    func syn(_ d: Data, _ o: Int) -> Int { Int(d[o]) << 21 | Int(d[o+1]) << 14 | Int(d[o+2]) << 7 | Int(d[o+3]) }

    func testV23() {
        let cover = CoverArt(data: Data([1, 2, 3]), mime: "image/jpeg", source: .embedded)
        let d = ID3Writer().write(tags: sample(), cover: cover, version: .v23)
        XCTAssertEqual(Array(d.prefix(5)), [0x49, 0x44, 0x33, 3, 0])
        XCTAssertEqual(syn(d, 6), d.count - 10)
        // TIT2: size big-endian, UTF-16 BOM
        XCTAssertEqual(String(decoding: d[10..<14], as: UTF8.self), "TIT2")
        let size = Int(d[14]) << 24 | Int(d[15]) << 16 | Int(d[16]) << 8 | Int(d[17])
        XCTAssertEqual(size, 1 + 2 + 4)
        XCTAssertEqual(Array(d[20..<23]), [1, 0xFF, 0xFE])
        let s = String(decoding: d, as: UTF8.self)
        for id in ["TPE1", "TPE2", "TALB", "TRCK", "TPOS", "TYER", "TCON", "TCMP", "APIC", "UFID", "TXXX"] { XCTAssertTrue(d.range(of: Data(id.utf8)) != nil, id) }
        XCTAssertNil(d.range(of: Data("TDRC".utf8)))
        XCTAssertTrue(s.contains("image/jpeg"))
        XCTAssertTrue(d.suffix(1024).allSatisfy { $0 == 0 })
    }

    func testV24() {
        let d = ID3Writer().write(tags: sample(), cover: nil, version: .v24)
        XCTAssertEqual(Array(d.prefix(5)), [0x49, 0x44, 0x33, 4, 0])
        XCTAssertNotNil(d.range(of: Data("TDRC".utf8)))
        XCTAssertNil(d.range(of: Data("TYER".utf8)))
        XCTAssertNil(d.range(of: Data("APIC".utf8)))
        XCTAssertEqual(syn(d, 14), 1 + "Té".utf8.count)      // synchsafe frame size
        XCTAssertEqual(d[20], 3)
        XCTAssertNotNil(d.range(of: Data("3/12".utf8)))
    }

    func testEmptyFieldsOmitted() {
        var t = Track(sourceURL: URL(fileURLWithPath: "/a.flac")); t.title = ""
        let d = ID3Writer().write(tags: t, cover: nil, version: .v23)
        XCTAssertEqual(d.count, 10 + 1024)
    }
}
