import XCTest
@testable import ToMP3

final class MP3EncoderTests: XCTestCase {
    static let ffmpeg = "/opt/homebrew/bin/ffmpeg"
    static let ffprobe = "/opt/homebrew/bin/ffprobe"
    var dir: URL!

    override func setUpWithError() throws {
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: Self.ffmpeg), "ffmpeg absent")
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ToMP3Tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { if let d = dir { try? FileManager.default.removeItem(at: d) } }

    @discardableResult
    func sh(_ exe: String, _ args: [String]) throws -> String {
        let p = Process(); p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = Pipe()
        try p.run()
        let d = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        return String(data: d, encoding: .utf8) ?? ""
    }

    func makeFLAC(seconds: Double, rate: Int = 44100, channels: Int = 2, name: String = "in.flac") throws -> URL {
        let u = dir.appendingPathComponent(name)
        try sh(Self.ffmpeg, ["-y", "-v", "error", "-f", "lavfi", "-i",
                             "sine=frequency=440:sample_rate=\(rate):duration=\(seconds)",
                             "-ac", "\(channels)", u.path])
        return u
    }

    func probe(_ u: URL, _ entry: String) throws -> Double {
        let s = try sh(Self.ffprobe, ["-v", "error", "-show_entries", entry, "-of", "default=nw=1:nk=1", u.path])
        return Double(s.trimmingCharacters(in: .whitespacesAndNewlines)) ?? -1
    }

    func testVBRAndCBR() async throws {
        let src = try makeFLAC(seconds: 5)
        let enc = MP3Encoder()
        let vbr = dir.appendingPathComponent("vbr.mp3"), cbr = dir.appendingPathComponent("cbr.mp3")
        let last = LockedBox(0.0)
        try await enc.encode(src: src, dst: vbr, quality: .standard) { last.value = $0 }
        XCTAssertEqual(last.value, 1.0)
        try await enc.encode(src: src, dst: cbr, quality: .max) { _ in }
        for u in [vbr, cbr] { XCTAssertEqual(try probe(u, "format=duration"), 5.0, accuracy: 0.05) }
        XCTAssertEqual(try probe(cbr, "format=bit_rate"), 320_000, accuracy: 8_000)
        XCTAssertGreaterThan(try probe(vbr, "format=bit_rate"), 8_000)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vbr.appendingPathExtension("part").path))
    }

    func testID3PrefixAndXing() async throws {
        let src = try makeFLAC(seconds: 3)
        // minimal ID3v2.3 header + 1000 bytes padding (syncsafe size = 1000)
        var id3 = Data("ID3".utf8) + Data([3, 0, 0, 0, 0, 0x07, 0x68])
        id3.append(Data(repeating: 0, count: 1000))
        let dst = dir.appendingPathComponent("tagged.mp3")
        try await MP3Encoder().encode(src: src, dst: dst, quality: .high, id3Prefix: id3) { _ in }
        let data = try Data(contentsOf: dst)
        XCTAssertEqual(data.prefix(3), Data("ID3".utf8))
        let tail = data.subdata(in: id3.count..<min(data.count, id3.count + 200))
        XCTAssertNotNil(tail.range(of: Data("Xing".utf8)) ?? tail.range(of: Data("Info".utf8)))
        XCTAssertEqual(try probe(dst, "format=duration"), 3.0, accuracy: 0.05)
    }

    func testResampleAndMono() async throws {
        let hi = try makeFLAC(seconds: 2, rate: 96000, name: "hi.flac")
        let mono = try makeFLAC(seconds: 2, channels: 1, name: "mono.flac")
        let a = dir.appendingPathComponent("a.mp3"), b = dir.appendingPathComponent("b.mp3")
        try await MP3Encoder().encode(src: hi, dst: a, quality: .standard) { _ in }
        try await MP3Encoder().encode(src: mono, dst: b, quality: .standard) { _ in }
        XCTAssertEqual(try probe(a, "format=duration"), 2.0, accuracy: 0.05)
        XCTAssertEqual(try probe(b, "format=duration"), 2.0, accuracy: 0.05)
    }

    func testCorruptedSource() async throws {
        let bad = dir.appendingPathComponent("bad.flac")
        try Data(repeating: 7, count: 5000).write(to: bad)
        let dst = dir.appendingPathComponent("bad.mp3")
        do {
            try await MP3Encoder().encode(src: bad, dst: dst, quality: .standard) { _ in }
            XCTFail("should throw")
        } catch is MP3EncoderError {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: dst.path))
    }

    func testCancellation() async throws {
        let src = try makeFLAC(seconds: 600)
        let dst = dir.appendingPathComponent("c.mp3")
        let t = Task { try await MP3Encoder().encode(src: src, dst: dst, quality: .max) { _ in } }
        try await Task.sleep(nanoseconds: 200_000_000)
        t.cancel()
        do { try await t.value; XCTFail("should cancel") } catch is CancellationError {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: dst.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dst.appendingPathExtension("part").path))
    }

    func testQueueWithRetry() async throws {
        let ok1 = try makeFLAC(seconds: 2, name: "1.flac"), ok2 = try makeFLAC(seconds: 3, name: "2.flac")
        let bad = dir.appendingPathComponent("bad.flac")
        try Data(repeating: 1, count: 100).write(to: bad)
        func job(_ s: URL, _ d: Double) -> ConversionJob {
            ConversionJob(src: s, dst: dir.appendingPathComponent(s.deletingPathExtension().lastPathComponent + ".mp3"),
                          quality: .standard, id3Prefix: nil, duration: d)
        }
        let jb = [job(ok1, 2), job(ok2, 3), job(bad, 1)]
        let q = ConversionQueue(maxWorkers: 2)
        await q.enqueue(jb)
        await q.waitUntilIdle()
        var s = await q.snapshot()
        XCTAssertEqual(s.succeeded, 2); XCTAssertEqual(s.failed, 1)
        XCTAssertEqual(s.overallProgress, 1.0, accuracy: 0.001)
        // fix bad file and retry
        try FileManager.default.removeItem(at: bad)
        try FileManager.default.copyItem(at: ok1, to: bad)
        await q.retryFailed()
        await q.waitUntilIdle()
        s = await q.snapshot()
        XCTAssertEqual(s.succeeded, 3); XCTAssertEqual(s.failed, 0)
    }

    func testQueueCancelAll() async throws {
        let src = try makeFLAC(seconds: 600)
        let q = ConversionQueue(maxWorkers: 1)
        await q.enqueue((0..<3).map { i in
            ConversionJob(src: src, dst: dir.appendingPathComponent("\(i).mp3"), quality: .max, id3Prefix: nil, duration: 600)
        })
        try await Task.sleep(nanoseconds: 200_000_000)
        await q.cancelAll()
        await q.waitUntilIdle()
        let s = await q.snapshot()
        XCTAssertEqual(s.cancelled, 3)
    }
}

final class LockedBox<T>: @unchecked Sendable {
    private let l = NSLock(); private var v: T
    init(_ v: T) { self.v = v }
    var value: T { get { l.lock(); defer { l.unlock() }; return v } set { l.lock(); v = newValue; l.unlock() } }
}
