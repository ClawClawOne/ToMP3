import Foundation

/// Recursively expands files/folders into .flac URLs.
struct LibraryScanner: LibraryScanning {
    static let maxDepth = 32
    init() {}

    func scan(_ urls: [URL]) async -> [URL] {
        scanSync(urls)
    }

    func scanSync(_ urls: [URL]) -> [URL] {
        let fm = FileManager.default
        var seen = Set<NSObject>()
        var seenPaths = Set<String>()
        var result: [URL] = []

        func add(_ url: URL) {
            let name = url.lastPathComponent
            guard url.pathExtension.lowercased() == "flac", !name.hasPrefix("."), !name.hasPrefix("._") else { return }
            let resolved = url.resolvingSymlinksInPath()
            if let id = try? resolved.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier as? NSObject {
                if !seen.insert(id).inserted { return }
            } else if !seenPaths.insert(resolved.standardizedFileURL.path).inserted { return }
            result.append(resolved)
        }

        for input in urls {
            let url = input.resolvingSymlinksInPath()
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                guard let en = fm.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
                                             options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
                for case let f as URL in en {
                    if Task.isCancelled { return result }
                    if en.level > Self.maxDepth { en.skipDescendants(); continue }
                    let vals = try? f.resourceValues(forKeys: [.isRegularFileKey])
                    if vals?.isRegularFile == true { add(f) }
                }
            } else {
                add(url)
            }
        }
        return result.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }
}
