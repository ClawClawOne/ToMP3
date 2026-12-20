import Foundation
import AVFoundation

enum MP3EncoderError: LocalizedError, Equatable {
    case cannotOpenSource(String)
    case corruptedSource(String)
    case lameInitFailed
    case diskFull
    case writeFailed(String)
    case encodingFailed(Int32)

    var errorDescription: String? {
        switch self {
        case .cannotOpenSource(let m): return "Impossible d'ouvrir le fichier source : \(m)"
        case .corruptedSource(let m): return "Fichier FLAC corrompu ou illisible : \(m)"
        case .lameInitFailed: return "Initialisation de l'encodeur MP3 impossible."
        case .diskFull: return "Espace disque insuffisant."
        case .writeFailed(let m): return "Écriture impossible : \(m)"
        case .encodingFailed(let c): return "Erreur d'encodage LAME (\(c))."
        }
    }
}

/// MP3 encoder able to prepend an ID3 block (tag written by the caller) to the stream.
protocol MP3PrefixEncoding: MP3Encoding {
    /// Same as `encode` but writes `id3Prefix` (if any) before the MP3 frames and
    /// fixes the Xing/Info frame accordingly. Output written to `dst.part` then renamed atomically.
    func encode(src: URL, dst: URL, quality: AudioQuality, id3Prefix: Data?, corruption: CorruptionPolicy,
                progress: @escaping @Sendable (Double) -> Void) async throws
}

extension MP3PrefixEncoding {
    func encode(src: URL, dst: URL, quality: AudioQuality, id3Prefix: Data?,
                progress: @escaping @Sendable (Double) -> Void) async throws {
        try await encode(src: src, dst: dst, quality: quality, id3Prefix: id3Prefix, corruption: .fail, progress: progress)
    }
}

final class MP3Encoder: MP3PrefixEncoding {
    init() {}

    func encode(src: URL, dst: URL, quality: AudioQuality,
                progress: @escaping @Sendable (Double) -> Void) async throws {
        try await encode(src: src, dst: dst, quality: quality, id3Prefix: nil, progress: progress)
    }

    func encode(src: URL, dst: URL, quality: AudioQuality, id3Prefix: Data?, corruption: CorruptionPolicy,
                progress: @escaping @Sendable (Double) -> Void) async throws {
        let task = Task.detached(priority: .userInitiated) {
            try MP3Encoder.run(src: src, dst: dst, quality: quality, id3Prefix: id3Prefix,
                               corruption: corruption, progress: progress)
        }
        try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    // MARK: - Synchronous core

    private static func isDiskFull(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSPOSIXErrorDomain && ns.code == Int(ENOSPC) { return true }
        if ns.domain == NSCocoaErrorDomain && ns.code == NSFileWriteOutOfSpaceError { return true }
        if let u = ns.userInfo[NSUnderlyingErrorKey] as? NSError { return isDiskFull(u) }
        return false
    }

    private static func run(src: URL, dst: URL, quality: AudioQuality, id3Prefix: Data?, corruption: CorruptionPolicy = .fail,
                            progress: @escaping @Sendable (Double) -> Void) throws {
        let fm = FileManager.default
        let part = dst.appendingPathExtension("part")

        guard fm.fileExists(atPath: src.path) else { throw MP3EncoderError.cannotOpenSource("fichier introuvable") }
        let dec: FLACDecoder
        do { dec = try FLACDecoder(url: src, lenient: corruption != .fail, fillSilence: corruption == .silence) }
        catch { throw MP3EncoderError.corruptedSource("\(error)") }
        let inRate = Double(dec.sampleRate)
        let totalFrames = Int64(dec.totalSamples)
        guard totalFrames > 0 else { throw MP3EncoderError.corruptedSource("fichier vide") }
        var outRate = inRate
        if inRate > 48000 { outRate = inRate.truncatingRemainder(dividingBy: 44100) == 0 ? 44100 : 48000 }
        let outChannels = dec.outChannels
        let expectedOutFrames = Int(Double(totalFrames) * outRate / inRate)

        guard let gf = lame_init() else { throw MP3EncoderError.lameInitFailed }
        defer { lame_close(gf) }
        lame_set_in_samplerate(gf, Int32(inRate))
        lame_set_out_samplerate(gf, Int32(outRate))
        lame_set_num_channels(gf, Int32(outChannels))
        lame_set_mode(gf, outChannels == 1 ? MONO : JOINT_STEREO)
        lame_set_quality(gf, 2)
        lame_set_num_samples(gf, UInt(clamping: expectedOutFrames))
        lame_set_write_id3tag_automatic(gf, 0)
        lame_set_bWriteVbrTag(gf, 1)
        switch quality.mode {
        case .vbr:
            lame_set_VBR(gf, vbr_mtrh)
            lame_set_VBR_q(gf, Int32(min(max(quality.vbrLevel, 0), 9)))
        case .cbr:
            lame_set_VBR(gf, vbr_off)
            lame_set_brate(gf, Int32(quality.cbrKbps))
        }
        guard lame_init_params(gf) >= 0 else { throw MP3EncoderError.lameInitFailed }

        try? fm.removeItem(at: part)
        try? fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard fm.createFile(atPath: part.path, contents: nil),
              let out = try? FileHandle(forWritingTo: part) else {
            throw MP3EncoderError.writeFailed("création de \(part.lastPathComponent)")
        }
        var finished = false
        defer {
            try? out.close()
            if !finished { try? fm.removeItem(at: part) }
        }

        func write(_ data: Data) throws {
            do { try out.write(contentsOf: data) }
            catch { throw isDiskFull(error) ? MP3EncoderError.diskFull : MP3EncoderError.writeFailed(error.localizedDescription) }
        }

        let prefixLen = id3Prefix?.count ?? 0
        if let p = id3Prefix, !p.isEmpty { try write(p) }

        var mp3 = [UInt8](repeating: 0, count: 65536)

        func encodeInterleaved(_ pcm: [Float]) throws {
            let n = Int32(pcm.count / outChannels)
            if n == 0 { return }
            let need = Int(Double(n) * 1.25 * (outRate > inRate ? 1 : inRate / outRate)) + 7200
            if mp3.count < need { mp3 = [UInt8](repeating: 0, count: need) }
            let ret: Int32 = pcm.withUnsafeBufferPointer { p in
                mp3.withUnsafeMutableBufferPointer { m in
                    if outChannels == 2 {
                        return lame_encode_buffer_interleaved_ieee_float(gf, p.baseAddress, n, m.baseAddress, Int32(m.count))
                    } else {
                        return lame_encode_buffer_ieee_float(gf, p.baseAddress, p.baseAddress, n, m.baseAddress, Int32(m.count))
                    }
                }
            }
            if ret < 0 { throw MP3EncoderError.encodingFailed(ret) }
            if ret > 0 { try write(Data(mp3[0..<Int(ret)])) }
        }

        var readFrames: Int64 = 0
        var lastReport = -1.0
        progress(0)
        while true {
            if Task.isCancelled { throw CancellationError() }
            let chunk: [Float]?
            do { chunk = try dec.readChunk() }
            catch { throw MP3EncoderError.corruptedSource("\(error)") }
            guard let pcm = chunk else { break }
            readFrames += Int64(pcm.count / outChannels)
            try encodeInterleaved(pcm)
            let p = min(Double(readFrames) / Double(totalFrames), 0.999)
            if p - lastReport >= 0.005 { lastReport = p; progress(p) }
        }
        if Task.isCancelled { throw CancellationError() }

        let fl = mp3.withUnsafeMutableBufferPointer { lame_encode_flush(gf, $0.baseAddress, Int32($0.count)) }
        if fl < 0 { throw MP3EncoderError.encodingFailed(fl) }
        if fl > 0 { try write(Data(mp3[0..<Int(fl)])) }

        // Rewrite the Xing/Info frame reserved at the start of the MP3 stream (after ID3).
        var tag = [UInt8](repeating: 0, count: 8192)
        let tagLen = tag.withUnsafeMutableBufferPointer { lame_get_lametag_frame(gf, $0.baseAddress, $0.count) }
        if tagLen > 0 && tagLen <= tag.count {
            do {
                try out.seek(toOffset: UInt64(prefixLen))
                try out.write(contentsOf: Data(tag[0..<tagLen]))
            } catch {
                throw isDiskFull(error) ? MP3EncoderError.diskFull : MP3EncoderError.writeFailed(error.localizedDescription)
            }
        }
        do { try out.synchronize(); try out.close() } catch { throw MP3EncoderError.writeFailed(error.localizedDescription) }

        if fm.fileExists(atPath: dst.path) {
            _ = try fm.replaceItemAt(dst, withItemAt: part)
        } else {
            try fm.moveItem(at: part, to: dst)
        }
        finished = true
        progress(1)
    }
}
