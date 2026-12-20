import Foundation

/// Resolves output paths from templates (SPECS F12-F14).
struct PathBuilder: PathBuilding {
    init() {}

    static let knownTokens: Set<String> = ["albumartist", "artist", "album", "year", "genre", "title", "track", "disc", "disc?", "disctotal", "tracktotal"]

    // MARK: Validation

    func validate(template: String) -> [String] {
        var errors: [String] = []
        var depth = 0
        for ch in template {
            if ch == "[" { depth += 1; if depth > 1 { errors.append("Groupes optionnels imbriqués non supportés."); break } }
            if ch == "]" { depth -= 1; if depth < 0 { break } }
        }
        if depth != 0 { errors.append("Crochets non appariés.") }
        var open = 0
        for ch in template { if ch == "{" { open += 1 } else if ch == "}" { open -= 1 }; if open < 0 || open > 1 { break } }
        if open != 0 { errors.append("Accolades non appariées.") }
        var names: [String] = []
        for m in Self.tokenRegex.matches(in: template, range: NSRange(template.startIndex..., in: template)) {
            let name = (template as NSString).substring(with: m.range(at: 1))
            names.append(name)
            if !Self.knownTokens.contains(name) { errors.append("Jeton inconnu : {\(name)}") }
        }
        if !names.contains("title") && !names.contains("track") { errors.append("Le gabarit doit contenir {title} ou {track}.") }
        return errors
    }

    static let tokenRegex = try! NSRegularExpression(pattern: #"\{([a-z?]+)(?::(\d+))?\}"#)

    // MARK: Output URL

    func outputURL(for track: Track, in album: Album?, settings: AppSettings) -> URL {
        if settings.outputDirMode == .sameFolder {
            return track.sourceURL.deletingPathExtension().appendingPathExtension("mp3")
        }
        let root = settings.customOutputDir ?? FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
        let rel = relativePath(for: track, in: album, template: settings.template)
        return rel.reduce(root) { $0.appendingPathComponent($1) }
    }

    /// Components relative to the output root; last one includes ".mp3".
    func relativePath(for track: Track, in album: Album?, template: OutputTemplate) -> [String] {
        let tpl: String
        if let album {
            tpl = (album.isCompilation || track.isCompilation) ? template.compilation : template.album
        } else {
            tpl = template.single
        }
        let ctx = Context(track: track, album: album)
        var comps = tpl.split(separator: "/", omittingEmptySubsequences: true).map { expand(String($0), ctx) }
        comps = comps.map(Self.sanitize)
        if comps.isEmpty { comps = ["Sans titre"] }
        var file = comps.removeLast()
        file = Self.truncateFilename(file.isEmpty ? "Sans titre" : file, ext: ".mp3")
        comps = comps.map { $0.isEmpty ? "Inconnu" : $0 }
        return comps + [file + ".mp3"]
    }

    /// Resolves collisions across a whole import (folders and files). Returns URL per track id.
    func outputURLs(for albums: [Album], singles: [Track] = [], settings: AppSettings) -> [UUID: URL] {
        var result: [UUID: URL] = [:]
        var used = Set<String>()
        func key(_ u: URL) -> String { u.path.precomposedStringWithCanonicalMapping.lowercased() }
        // album dir collisions
        var albumDirs: [String: UUID] = [:]
        var suffix: [UUID: Int] = [:]
        for a in albums {
            guard let first = a.tracks.first else { continue }
            let dir = outputURL(for: first, in: a, settings: settings).deletingLastPathComponent()
            let k = key(dir)
            if let owner = albumDirs[k], owner != a.id {
                var n = 2
                while albumDirs[key(Self.appendSuffix(dir, " (\(n))"))] != nil { n += 1 }
                suffix[a.id] = n
                albumDirs[key(Self.appendSuffix(dir, " (\(n))"))] = a.id
            } else { albumDirs[k] = a.id }
        }
        func uniq(_ url: URL) -> URL {
            var u = url
            var n = 2
            while !used.insert(key(u)).inserted {
                let base = url.deletingPathExtension()
                u = URL(fileURLWithPath: base.path + " \(n)").appendingPathExtension("mp3")
                n += 1
            }
            return u
        }
        for a in albums {
            for t in a.tracks {
                var u = outputURL(for: t, in: a, settings: settings)
                if let n = suffix[a.id], settings.outputDirMode == .custom {
                    let dir = Self.appendSuffix(u.deletingLastPathComponent(), " (\(n))")
                    u = dir.appendingPathComponent(u.lastPathComponent)
                }
                result[t.id] = uniq(u)
            }
        }
        for t in singles { result[t.id] = uniq(outputURL(for: t, in: nil, settings: settings)) }
        return result
    }

    private static func appendSuffix(_ url: URL, _ s: String) -> URL {
        url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + s)
    }

    // MARK: Expansion

    struct Context {
        let track: Track
        let album: Album?
        var albumArtist: String {
            let v = track.albumArtist.nilIfEmpty ?? album?.albumArtist.nilIfEmpty ?? track.artist.nilIfEmpty
            return v ?? "Artiste inconnu"
        }
        var albumTitle: String {
            track.album.nilIfEmpty ?? album?.title.nilIfEmpty ?? track.sourceURL.deletingLastPathComponent().lastPathComponent.nilIfEmpty ?? "Album inconnu"
        }
        var discTotal: Int {
            max(track.discTotal ?? 1, album?.tracks.compactMap { $0.discNumber }.max() ?? 1, album?.tracks.compactMap { $0.discTotal }.max() ?? 1, track.discNumber ?? 1)
        }
        var disc: Int { track.discNumber ?? 1 }
        var tracksOnDisc: Int {
            guard let album else { return track.trackTotal ?? 0 }
            let n = album.tracks.filter { ($0.discNumber ?? 1) == disc }
            return max(n.count, n.compactMap { $0.trackNumber }.max() ?? 0, track.trackTotal ?? 0)
        }
    }

    private func value(_ name: String, _ width: Int?, _ c: Context) -> String {
        func pad(_ n: Int?, minWidth: Int? = nil) -> String {
            guard let n else { return "" }
            let w = max(width ?? 0, c.tracksOnDisc > 99 && width != nil ? 3 : 0)
            _ = minWidth
            return w > 0 ? String(format: "%0\(w)d", n) : String(n)
        }
        switch name {
        case "albumartist": return c.albumArtist
        case "artist": return c.track.artist.nilIfEmpty ?? c.albumArtist
        case "album": return c.albumTitle
        case "year": return (c.track.year ?? c.album?.year).map { String(format: "%04d", $0) } ?? ""
        case "genre": return c.track.genre ?? ""
        case "title": return c.track.title.nilIfEmpty ?? FLACTagReader.fallbackTitle(c.track.sourceURL).nilIfEmpty ?? "Sans titre"
        case "track": return pad(c.track.trackNumber)
        case "disc": return String(c.disc)
        case "disc?": return c.discTotal > 1 ? String(c.disc) : ""
        case "disctotal": return String(c.discTotal)
        case "tracktotal": return c.tracksOnDisc > 0 ? String(c.tracksOnDisc) : ""
        default: return ""
        }
    }

    /// Expands a single path component (no "/"), handling [optional] groups.
    private func expand(_ comp: String, _ ctx: Context) -> String {
        var out = ""
        var group = ""
        var inGroup = false
        var groupEmpty = false
        func subst(_ s: String) -> (String, Bool) {
            var res = ""
            var empty = false
            var last = s.startIndex
            let ns = s as NSString
            for m in Self.tokenRegex.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                let r = Range(m.range, in: s)!
                res += s[last..<r.lowerBound]
                let name = ns.substring(with: m.range(at: 1))
                let width = m.range(at: 2).location != NSNotFound ? Int(ns.substring(with: m.range(at: 2))) : nil
                let v = value(name, width, ctx)
                if v.isEmpty { empty = true }
                res += v
                last = r.upperBound
            }
            res += s[last...]
            return (res, empty)
        }
        for ch in comp {
            if ch == "[" && !inGroup { inGroup = true; group = ""; continue }
            if ch == "]" && inGroup {
                let (s, e) = subst(group); groupEmpty = e
                if !groupEmpty { out += s }
                inGroup = false; continue
            }
            if inGroup { group.append(ch) } else { out.append(ch) }
        }
        if inGroup { out += group }
        return subst(out).0
    }

    // MARK: Sanitisation

    static let reserved: Set<String> = ["CON", "PRN", "AUX", "NUL", "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9",
                                        "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9"]

    static func sanitize(_ input: String) -> String {
        var s = input.precomposedStringWithCanonicalMapping
        s = String(String.UnicodeScalarView(s.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }))
        s = s.replacingOccurrences(of: ": ", with: " - ")
        for c in [":", "/", "\\"] { s = s.replacingOccurrences(of: c, with: "-") }
        s = s.replacingOccurrences(of: "\"", with: "'")
        s = String(s.filter { !"*?<>|".contains($0) })
        while s.contains("  ") { s = s.replacingOccurrences(of: "  ", with: " ") }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: " .").union(.whitespaces))
        if s.count > 200 { s = String(s.prefix(200)).trimmingCharacters(in: CharacterSet(charactersIn: " .")) }
        let stem = s.split(separator: ".").first.map(String.init) ?? s
        if reserved.contains(stem.uppercased()) { s += "_" }
        return s
    }

    static func truncateFilename(_ name: String, ext: String) -> String {
        var n = name
        let limit = 255 - ext.utf8.count
        while n.utf8.count > limit, !n.isEmpty { n.removeLast() }
        return n.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
    }
}
