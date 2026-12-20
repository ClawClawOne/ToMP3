import Foundation

enum FLACDecoderError: Error {
    case cannotOpen(String)
    case decode(String)
}

/// FLAC decoder backed by libFLAC (statically linked). Yields interleaved Float32 PCM
/// with at most 2 channels. Robust against ID3-prefixed files and odd metadata that Core Audio rejects.
final class FLACDecoder {
    private final class Context {
        var sampleRate: Int = 0
        var channels: Int = 0
        var bps: Int = 0
        var totalSamples: UInt64 = 0
        var outChannels: Int = 0
        var pending: [Float] = []
        var error: String?
        var decodedFrames: Int = 0
        var fixedBlock: Int = 4096
        var lenient = false
        var fillSilence = false
        var afterError = false
        var repairedFrames: Int = 0
    }

    private let decoder: UnsafeMutablePointer<FLAC__StreamDecoder>
    private let ctx = Context()
    private var finished = false

    var sampleRate: Int { ctx.sampleRate }
    var sourceChannels: Int { ctx.channels }
    var outChannels: Int { ctx.outChannels }
    var totalSamples: UInt64 { ctx.totalSamples }

    /// Seconds of audio lost to corrupted frames (cut or replaced by silence; lenient mode only).
    var repairedSeconds: Double { Double(ctx.repairedFrames) / Double(max(ctx.sampleRate, 1)) }

    init(url: URL, lenient: Bool = false, fillSilence: Bool = false) throws {
        ctx.lenient = lenient
        ctx.fillSilence = fillSilence
        guard let d = FLAC__stream_decoder_new() else { throw FLACDecoderError.cannotOpen("allocation") }
        decoder = d
        _ = FLAC__stream_decoder_set_md5_checking(d, 0)
        let ptr = Unmanaged.passUnretained(ctx).toOpaque()

        let writeCB: FLAC__StreamDecoderWriteCallback = { _, frame, buffer, client in
            guard let client, let frame, let buffer else { return FLAC__STREAM_DECODER_WRITE_STATUS_ABORT }
            let c = Unmanaged<Context>.fromOpaque(client).takeUnretainedValue()
            let n = Int(frame.pointee.header.blocksize)
            let ch = Int(frame.pointee.header.channels)
            let bps = Int(frame.pointee.header.bits_per_sample)
            if c.outChannels == 0 { c.channels = ch; c.outChannels = min(ch, 2); c.bps = bps }
            let scale = 1.0 / Float(Int64(1) << Int64(max(bps, 1) - 1))
            let oc = c.outChannels
            // After an error libFLAC delivers zero-filled frames (up to ~5 s) before resyncing.
            // In cut mode drop them so no silence remains.
            if c.afterError {
                var allZero = true
                outer: for k in 0..<oc {
                    guard let p = buffer[k] else { break }
                    for i in 0..<n where p[i] != 0 { allZero = false; break outer }
                }
                if allZero && c.lenient && !c.fillSilence {
                    c.decodedFrames += n
                    c.repairedFrames += n
                    return FLAC__STREAM_DECODER_WRITE_STATUS_CONTINUE
                }
                if !allZero { c.afterError = false }
            }
            if c.lenient {
                let h = frame.pointee.header
                let pos: Int = h.number_type == FLAC__FRAME_NUMBER_TYPE_SAMPLE_NUMBER
                    ? Int(h.number.sample_number) : Int(h.number.frame_number) * c.fixedBlock
                let gap = pos - c.decodedFrames
                if gap > 0 && (c.totalSamples == 0 || gap < Int(c.totalSamples)) {
                    if c.fillSilence { c.pending.append(contentsOf: repeatElement(Float(0), count: gap * oc)) }
                    c.repairedFrames += gap
                    c.decodedFrames += gap
                }
            }
            c.decodedFrames += n
            c.pending.reserveCapacity(c.pending.count + n * oc)
            for i in 0..<n {
                for k in 0..<oc {
                    guard let p = buffer[k] else { return FLAC__STREAM_DECODER_WRITE_STATUS_ABORT }
                    c.pending.append(Float(p[i]) * scale)
                }
            }
            return FLAC__STREAM_DECODER_WRITE_STATUS_CONTINUE
        }
        let metaCB: FLAC__StreamDecoderMetadataCallback = { _, meta, client in
            guard let client, let meta else { return }
            let c = Unmanaged<Context>.fromOpaque(client).takeUnretainedValue()
            if meta.pointee.type == FLAC__METADATA_TYPE_STREAMINFO {
                let si = meta.pointee.data.stream_info
                c.sampleRate = Int(si.sample_rate)
                c.channels = Int(si.channels)
                c.outChannels = min(Int(si.channels), 2)
                c.bps = Int(si.bits_per_sample)
                c.totalSamples = UInt64(si.total_samples)
                c.fixedBlock = Int(si.min_blocksize)
            }
        }
        let errCB: FLAC__StreamDecoderErrorCallback = { _, status, client in
            guard let client else { return }
            let c = Unmanaged<Context>.fromOpaque(client).takeUnretainedValue()
            c.afterError = true
            if c.error == nil { c.error = "erreur de flux FLAC (code \(status.rawValue))" }
        }
        let st = FLAC__stream_decoder_init_file(d, url.path, writeCB, metaCB, errCB, ptr)
        guard st == FLAC__STREAM_DECODER_INIT_STATUS_OK else {
            throw FLACDecoderError.cannotOpen("init \(st.rawValue)")
        }
        guard FLAC__stream_decoder_process_until_end_of_metadata(d) != 0, ctx.sampleRate > 0 else {
            throw FLACDecoderError.decode(ctx.error ?? "métadonnées illisibles")
        }
    }

    deinit {
        FLAC__stream_decoder_finish(decoder)
        FLAC__stream_decoder_delete(decoder)
    }

    private func padTail() -> [Float]? {
        guard ctx.lenient, ctx.fillSilence, ctx.totalSamples > 0 else { return nil }
        let missing = Int(ctx.totalSamples) - ctx.decodedFrames
        guard missing > 0 else { return nil }
        ctx.repairedFrames += missing
        ctx.decodedFrames += missing
        return [Float](repeating: 0, count: missing * ctx.outChannels)
    }

    /// Next block of interleaved samples (outChannels), or nil at end of stream.
    func readChunk() throws -> [Float]? {
        while ctx.pending.isEmpty {
            if finished { return nil }
            if FLAC__stream_decoder_process_single(decoder) == 0 {
                if ctx.lenient { finished = true; return padTail() }
                throw FLACDecoderError.decode(ctx.error ?? "erreur de décodage")
            }
            if ctx.error != nil && !ctx.lenient {
                let t = Double(ctx.decodedFrames) / Double(max(ctx.sampleRate, 1))
                let mm = Int(t) / 60, ss = Int(t) % 60
                throw FLACDecoderError.decode("fichier source endommagé vers \(mm):\(String(format: "%02d", ss)) (\(ctx.error ?? ""))")
            }
            let state = FLAC__stream_decoder_get_state(decoder)
            if state == FLAC__STREAM_DECODER_END_OF_STREAM {
                finished = true
                if ctx.pending.isEmpty { return padTail() }
            }
            else if state == FLAC__STREAM_DECODER_ABORTED { throw FLACDecoderError.decode(ctx.error ?? "abandon") }
        }
        let out = ctx.pending
        ctx.pending.removeAll(keepingCapacity: true)
        return out
    }
}
