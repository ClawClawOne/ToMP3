import SwiftUI
import Observation
import AppKit

enum Phase { case empty, loaded, converting, done }

@Observable @MainActor
final class AppModel {
    var albums: [Album] = []
    var phase: Phase = .empty
    var isLoading = false
    var notice: String?
    var settings: AppSettings { didSet { saveSettings() } }

    // conversion
    var overall: Double = 0
    var doneCount = 0
    var failedCount = 0
    var totalCount = 0
    var bytesIn: Int64 = 0
    var bytesOut: Int64 = 0
    var firstOutput: URL?
    var editingAlbumID: UUID?
    var onlineAlbumID: UUID?

    private let queue = ConversionQueue()
    private var outputs: [UUID: URL] = [:]
    private var updatesTask: Task<Void, Never>?
    let provider = MusicBrainzProvider()

    init() {
        var s = AppSettings()
        if let d = UserDefaults.standard.data(forKey: "settings"),
           let v = try? JSONDecoder().decode(AppSettings.self, from: d) { s = v }
        if s.customOutputDir == nil {
            s.customOutputDir = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first?.appendingPathComponent("ToMP3")
        }
        settings = s
    }

    private func saveSettings() {
        if let d = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(d, forKey: "settings") }
    }

    var allTracks: [Track] { albums.flatMap(\.tracks) }
    var selectedTracks: [Track] { allTracks.filter(\.includeInConversion) }
    var canConvert: Bool { phase == .loaded && !selectedTracks.isEmpty }

    var estimatedBytes: Int64 {
        selectedTracks.reduce(0) { $0 + Int64(Estimate.bytes(duration: $1.duration, quality: settings.quality)) }
    }

    // MARK: Import

    func importURLs(_ urls: [URL]) {
        guard phase != .converting, !urls.isEmpty else { return }
        isLoading = true; notice = nil
        let s = settings
        Task {
            let (new, bad) = await ImportPipeline.load(urls, settings: s)
            isLoading = false
            if new.isEmpty {
                notice = bad > 0 ? "Aucun fichier FLAC lisible (\(bad) illisible(s))." : "Aucun fichier FLAC trouvé."
                return
            }
            if phase == .done { albums = [] }
            // merge: regroup everything to keep albums consistent
            let known = Set(allTracks.map(\.sourceURL))
            let fresh = new.map { a -> Album in var c = a; c.tracks = a.tracks.filter { !known.contains($0.sourceURL) }; return c }.filter { !$0.tracks.isEmpty }
            albums.append(contentsOf: fresh)
            phase = .loaded
            if bad > 0 { notice = "\(bad) fichier(s) illisible(s) ignoré(s)." }
        }
    }

    func openPanel() {
        let p = NSOpenPanel()
        p.canChooseFiles = true; p.canChooseDirectories = true; p.allowsMultipleSelection = true
        p.allowedContentTypes = [.init(filenameExtension: "flac") ?? .audio, .folder]
        p.message = "Choisissez des fichiers FLAC ou un dossier d’album"
        if p.runModal() == .OK { importURLs(p.urls) }
    }

    func chooseOutputDir() {
        let p = NSOpenPanel()
        p.canChooseFiles = false; p.canChooseDirectories = true; p.canCreateDirectories = true
        p.prompt = "Choisir"
        if p.runModal() == .OK, let u = p.url {
            settings.outputDirMode = .custom; settings.customOutputDir = u
        }
    }

    func removeTrack(_ id: UUID) {
        for i in albums.indices {
            if let j = albums[i].tracks.firstIndex(where: { $0.id == id }) {
                albums[i].tracks[j].includeInConversion.toggle()
            }
        }
    }

    func clearAll() {
        albums = []; phase = .empty; notice = nil; overall = 0
    }

    func updateAlbum(_ id: UUID, _ f: (inout Album) -> Void) {
        if let i = albums.firstIndex(where: { $0.id == id }) { f(&albums[i]) }
    }

    func setCover(albumID: UUID, url: URL) {
        guard let d = try? Data(contentsOf: url), CoverResolver.isDecodable(d) else { notice = "Image illisible."; return }
        let mime = url.pathExtension.lowercased() == "png" ? "image/png" : "image/jpeg"
        updateAlbum(albumID) { $0.cover = CoverArt(data: d, mime: mime, source: .manual); $0.warnings.removeAll { $0 == .missingCover || $0 == .lowResolutionCover } }
    }

    // MARK: Conversion

    func convert() {
        guard canConvert else { return }
        let plan = ConversionPlanner.plan(albums: albums, settings: settings)
        outputs = plan.outputs
        firstOutput = plan.outputs.values.first
        for i in albums.indices { for j in albums[i].tracks.indices {
            let id = albums[i].tracks[j].id
            albums[i].tracks[j].status = plan.skipped.contains(id) ? .skipped : .pending
        } }
        totalCount = plan.jobs.count; doneCount = 0; failedCount = 0; overall = 0
        bytesIn = 0; bytesOut = 0
        phase = .converting
        let q = queue
        updatesTask?.cancel()
        updatesTask = Task { [weak self] in
            await q.reset()
            await q.enqueue(plan.jobs)
            let stream = await q.updates()
            for await snap in stream {
                guard let self else { return }
                self.apply(snap)
                if !snap.isRunning { self.finish(snap); break }
            }
        }
    }

    private func apply(_ snap: ConversionQueueSnapshot) {
        overall = snap.overallProgress
        doneCount = snap.succeeded; failedCount = snap.failed
        for i in albums.indices { for j in albums[i].tracks.indices {
            let id = albums[i].tracks[j].id
            guard let st = snap.states[id] else { continue }
            switch st {
            case .pending: albums[i].tracks[j].status = .pending
            case .running(let p): albums[i].tracks[j].status = .converting(progress: p)
            case .done: albums[i].tracks[j].status = .done
            case .failed(let m): albums[i].tracks[j].status = .failed(m)
            case .cancelled: albums[i].tracks[j].status = .pending
            }
        } }
    }

    private func finish(_ snap: ConversionQueueSnapshot) {
        let ok = Set(snap.states.compactMap { $0.value == .done ? $0.key : nil })
        ConversionPlanner.copyCovers(albums: albums, outputs: outputs, succeeded: ok, settings: settings)
        let fm = FileManager.default
        for t in allTracks where ok.contains(t.id) {
            bytesIn += (try? fm.attributesOfItem(atPath: t.sourceURL.path)[.size] as? Int64) ?? 0
            if let o = outputs[t.id] { bytesOut += (try? fm.attributesOfItem(atPath: o.path)[.size] as? Int64) ?? 0 }
        }
        if snap.cancelled > 0 && snap.succeeded == 0 && snap.failed == 0 { phase = .loaded } else { phase = .done }
    }

    func cancel() { Task { await queue.cancelAll() } }

    func retryFailed() {
        phase = .converting
        updatesTask?.cancel()
        let q = queue
        updatesTask = Task { [weak self] in
            await q.retryFailed()
            let stream = await q.updates()
            for await snap in stream {
                guard let self else { return }
                self.apply(snap)
                if !snap.isRunning { self.finish(snap); break }
            }
        }
    }

    func newConversion() { clearAll() }

    func revealInFinder() {
        if let u = firstOutput, FileManager.default.fileExists(atPath: u.path) {
            NSWorkspace.shared.activateFileViewerSelecting([u])
        } else if let d = settings.customOutputDir {
            NSWorkspace.shared.open(d)
        }
    }

    func outputPreview(for album: Album) -> String {
        guard let t = album.tracks.first else { return "" }
        let rel = PathBuilder().relativePath(for: t, in: album, template: settings.template)
        return rel.joined(separator: "/")
    }

    func outputName(for track: Track) -> String? { outputs[track.id]?.lastPathComponent }
}

enum Estimate {
    static func kbps(_ q: AudioQuality) -> Int {
        if q.mode == .cbr { return q.cbrKbps }
        let table = [245, 225, 190, 175, 165, 130, 115, 100, 85, 65]
        return table[min(max(q.vbrLevel, 0), 9)]
    }
    static func bytes(duration: TimeInterval, quality: AudioQuality) -> Int { Int(duration * Double(kbps(quality)) * 125) }
    static func size(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }
    static func time(_ s: TimeInterval) -> String {
        let t = Int(s.rounded()); return String(format: "%d:%02d", t / 60, t % 60)
    }
    static func label(_ q: AudioQuality) -> String {
        q.mode == .cbr ? "CBR \(q.cbrKbps) kb/s" : "VBR V\(q.vbrLevel) · ≈ \(kbps(q)) kb/s"
    }
}
