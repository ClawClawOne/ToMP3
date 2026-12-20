import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Picks a cover (embedded > folder files) and resizes it.
struct CoverResolver: CoverResolving {
    init() {}

    static let names = ["cover", "folder", "front", "albumart", "album", "artwork"]
    static let exts = ["jpg", "jpeg", "png"]

    func resolve(for album: Album, embedded: [CoverArt], folder: URL?) -> CoverArt? {
        // Most frequent embedded image, ties -> first.
        var counts: [Data: Int] = [:]
        for c in embedded where Self.isDecodable(c.data) { counts[c.data, default: 0] += 1 }
        if let best = embedded.filter({ Self.isDecodable($0.data) }).max(by: { (counts[$0.data] ?? 0) < (counts[$1.data] ?? 0) }) {
            // max(by:) returns last of equal maxima; pick first with max count
            let maxCount = counts[best.data] ?? 0
            let firstBest = embedded.first { (counts[$0.data] ?? 0) == maxCount && Self.isDecodable($0.data) } ?? best
            return CoverArt(data: firstBest.data, mime: firstBest.mime, source: .embedded)
        }
        guard let folder = folder ?? album.sourceFolder else { return nil }
        var dirs = [folder]
        if Self.isDiscFolder(folder.lastPathComponent) { dirs.append(folder.deletingLastPathComponent()) }
        for dir in dirs {
            if let c = Self.folderCover(in: dir) { return c }
        }
        return nil
    }

    static func isDiscFolder(_ name: String) -> Bool {
        name.range(of: #"^(cd|disc|disk|disque)\s*[-_ ]?\d+$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func folderCover(in dir: URL) -> CoverArt? {
        guard let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return nil }
        let images = items.filter { exts.contains($0.pathExtension.lowercased()) && !$0.lastPathComponent.hasPrefix("._") }
        func load(_ u: URL) -> CoverArt? {
            guard let d = try? Data(contentsOf: u), isDecodable(d) else { return nil }
            let mime = u.pathExtension.lowercased() == "png" ? "image/png" : "image/jpeg"
            return CoverArt(data: d, mime: mime, source: .folder)
        }
        for n in names {
            for e in exts {
                if let u = images.first(where: { $0.deletingPathExtension().lastPathComponent.lowercased() == n && $0.pathExtension.lowercased() == e }),
                   let c = load(u) { return c }
            }
        }
        if images.count == 1, let c = load(images[0]) { return c }
        return nil
    }

    static func isDecodable(_ data: Data) -> Bool {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(src) > 0 else { return false }
        return CGImageSourceCreateImageAtIndex(src, 0, nil) != nil
    }

    static func pixelSize(_ data: Data) -> (Int, Int)? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (w, h)
    }

    // MARK: Resize

    func resize(_ cover: CoverArt, to mode: CoverResize) -> CoverArt {
        CoverResizer.resize(cover, to: mode)
    }
}

enum CoverResizer {
    static let maxBytes = 2 * 1024 * 1024

    static func resize(_ cover: CoverArt, to mode: CoverResize) -> CoverArt {
        guard case .maxPixels(let limit) = mode, limit > 0,
              let src = CGImageSourceCreateWithData(cover.data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int
        else { return cover }
        let hasAlpha = (props[kCGImagePropertyHasAlpha] as? Bool) ?? false
        let isPNG = cover.mime == "image/png"
        let needsResize = max(w, h) > limit
        // Conforming image: copied without re-encoding (guard: APIC <= 2 MB).
        if !needsResize && cover.data.count <= maxBytes { return cover }

        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: needsResize ? limit : max(w, h),
        ]
        guard let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return cover }
        let keepPNG = isPNG && hasAlpha
        let type = keepPNG ? UTType.png : UTType.jpeg
        for q in [0.85, 0.75, 0.6] {
            let out = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil) else { return cover }
            let dprops: [CFString: Any] = keepPNG ? [:] : [kCGImageDestinationLossyCompressionQuality: q]
            CGImageDestinationAddImage(dest, img, dprops as CFDictionary)
            guard CGImageDestinationFinalize(dest) else { return cover }
            if out.length <= maxBytes || keepPNG || q == 0.6 {
                return CoverArt(data: out as Data, mime: keepPNG ? "image/png" : "image/jpeg", source: cover.source)
            }
        }
        return cover
    }
}
