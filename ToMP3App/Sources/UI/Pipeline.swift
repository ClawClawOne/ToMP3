import Foundation

/// Import + conversion pipeline, UI-independent (also used by --headless).
enum ImportPipeline {
    static func load(_ urls: [URL], settings: AppSettings) async -> (albums: [Album], unreadable: Int) {
        let files = await LibraryScanner().scan(urls)
        var items: [TrackMetadata] = []
        var bad = 0
        let reader = FLACTagReader()
        for f in files {
            if let m = try? reader.read(url: f) { items.append(m) } else { bad += 1 }
        }
        var albums = AlbumGrouper().group(items)
        for i in albums.indices {
            if let c = albums[i].cover { albums[i].cover = CoverResizer.resize(c, to: settings.coverResize) }
        }
        return (albums, bad)
    }
}

struct ConversionPlan {
    var jobs: [ConversionJob] = []
    var skipped: [UUID] = []
    /// track id -> output url
    var outputs: [UUID: URL] = [:]
}

enum ConversionPlanner {
    static func plan(albums: [Album], settings: AppSettings) -> ConversionPlan {
        var plan = ConversionPlan()
        let included = albums.map { a -> Album in
            var c = a; c.tracks = a.tracks.filter { $0.includeInConversion }; return c
        }.filter { !$0.tracks.isEmpty }
        let urls = PathBuilder().outputURLs(for: included, settings: settings)
        let writer = ID3Writer()
        for a in included {
            let cover = a.cover.map { CoverResizer.resize($0, to: settings.coverResize) }
            for var t in a.tracks {
                guard let dst = urls[t.id] else { continue }
                plan.outputs[t.id] = dst
                if !settings.overwriteExisting && FileManager.default.fileExists(atPath: dst.path) {
                    plan.skipped.append(t.id); continue
                }
                if t.trackTotal == nil { t.trackTotal = a.tracks.filter { ($0.discNumber ?? 1) == (t.discNumber ?? 1) }.count }
                if t.album.isEmpty { t.album = a.title }
                if t.albumArtist.isEmpty { t.albumArtist = a.albumArtist }
                if t.year == nil { t.year = a.year }
                if a.isCompilation { t.isCompilation = true }
                let prefix = writer.write(tags: t, cover: cover, version: settings.id3Version)
                plan.jobs.append(ConversionJob(id: t.id, src: t.sourceURL, dst: dst, quality: settings.quality,
                                               id3Prefix: prefix, duration: t.duration,
                                               corruption: settings.corruptionPolicy ?? .fail))
            }
        }
        return plan
    }

    /// Writes cover.jpg/png next to the MP3 files of each album that had at least one success.
    static func copyCovers(albums: [Album], outputs: [UUID: URL], succeeded: Set<UUID>, settings: AppSettings) {
        guard settings.copyCoverToFolder else { return }
        for a in albums {
            guard let cover = a.cover else { continue }
            guard let dir = a.tracks.first(where: { succeeded.contains($0.id) }).flatMap({ outputs[$0.id] })?.deletingLastPathComponent() else { continue }
            let c = CoverResizer.resize(cover, to: settings.coverResize)
            let name = c.mime == "image/png" ? "cover.png" : "cover.jpg"
            let url = dir.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: url.path) { try? c.data.write(to: url) }
        }
    }
}

enum Headless {
    /// --headless <input> <output> [quality: standard|high|max]
    static func run(args: [String]) async -> Int32 {
        guard args.count >= 2 else { print("usage: --headless <input> <output> [standard|high|max]"); return 2 }
        var s = AppSettings()
        s.outputDirMode = .custom
        s.customOutputDir = URL(fileURLWithPath: args[1])
        if args.count > 2, let p = QualityPreset(rawValue: args[2]) { s.quality = .from(preset: p) }
        if args.contains("--repair") { s.corruptionPolicy = .cut }
        if args.contains("--silence") { s.corruptionPolicy = .silence }
        let (albums, bad) = await ImportPipeline.load([URL(fileURLWithPath: args[0])], settings: s)
        print("albums=\(albums.count) tracks=\(albums.flatMap(\.tracks).count) unreadable=\(bad)")
        let plan = ConversionPlanner.plan(albums: albums, settings: s)
        let q = ConversionQueue()
        await q.enqueue(plan.jobs)
        await q.waitUntilIdle()
        let snap = await q.snapshot()
        var ok = Set<UUID>()
        for (id, st) in snap.states { if st == .done { ok.insert(id) } else if case .failed(let m) = st { print("FAILED \(id): \(m)") } }
        ConversionPlanner.copyCovers(albums: albums, outputs: plan.outputs, succeeded: ok, settings: s)
        print("done=\(snap.succeeded) failed=\(snap.failed) skipped=\(plan.skipped.count)")
        return snap.failed == 0 && snap.succeeded > 0 ? 0 : 1
    }
}
