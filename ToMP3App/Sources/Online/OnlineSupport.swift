import Foundation
import Network

enum OnlineError: Error, Equatable, LocalizedError {
    case offline
    case notFound
    case rateLimited
    case httpStatus(Int)
    case decoding(String)
    case invalidURL

    var errorDescription: String? {
        switch self {
        case .offline: return "Réseau indisponible."
        case .notFound: return "Ressource introuvable."
        case .rateLimited: return "MusicBrainz est occupé, réessayez plus tard."
        case .httpStatus(let c): return "Erreur HTTP \(c)."
        case .decoding(let m): return "Réponse illisible : \(m)"
        case .invalidURL: return "URL invalide."
        }
    }
}

enum OnlineConfig {
    /// MusicBrainz requires a real contact (URL or e-mail). Override with the `ToMP3ContactURL` Info.plist key.
    static let userAgent: String = {
        let contact = (Bundle.main.object(forInfoDictionaryKey: "ToMP3ContactURL") as? String)
            .flatMap { $0.isEmpty ? nil : $0 } ?? "https://github.com/ClawClawOne/ToMP3"
        return "ToMP3/1.0 (\(contact))"
    }()
}

/// Serializes requests: at most one per `interval` seconds (MusicBrainz policy: 1 req/s).
actor RateLimiter {
    private let interval: TimeInterval
    private var nextSlot = Date.distantPast

    init(interval: TimeInterval = 1.0) { self.interval = interval }

    func acquire() async throws {
        let now = Date()
        let start = max(now, nextSlot)
        nextSlot = start.addingTimeInterval(interval)
        let delay = start.timeIntervalSince(now)
        if delay > 0 { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
    }
}

/// Shared HTTP layer: ephemeral session, User-Agent, retry on 429/503 honoring Retry-After.
struct HTTPFetcher: Sendable {
    var session: URLSession
    var limiter: RateLimiter?
    var maxAttempts = 3
    var maxRetryDelay: TimeInterval = 10
    var defaultRetryDelay: TimeInterval = 2

    static func makeSession(protocolClasses: [AnyClass]? = nil) -> URLSession {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        c.timeoutIntervalForResource = 40
        c.waitsForConnectivity = false
        if let p = protocolClasses { c.protocolClasses = p }
        return URLSession(configuration: c)
    }

    func get(_ url: URL, accept: String) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.setValue(OnlineConfig.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(accept, forHTTPHeaderField: "Accept")
        var attempt = 0
        while true {
            attempt += 1
            try await limiter?.acquire()
            try Task.checkCancellation()
            let data: Data, response: URLResponse
            do {
                (data, response) = try await session.data(for: request)
            } catch let e as URLError {
                if e.code == .cancelled { throw CancellationError() }
                if Self.offlineCodes.contains(e.code) { throw OnlineError.offline }
                throw e
            }
            guard let http = response as? HTTPURLResponse else { throw OnlineError.httpStatus(-1) }
            switch http.statusCode {
            case 200..<300: return (data, http)
            case 404: throw OnlineError.notFound
            case 429, 503:
                if attempt >= maxAttempts { throw OnlineError.rateLimited }
                let ra = http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init) ?? defaultRetryDelay
                let wait = min(max(ra, 0), maxRetryDelay)
                if wait > 0 { try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            default: throw OnlineError.httpStatus(http.statusCode)
            }
        }
    }

    static let offlineCodes: Set<URLError.Code> = [
        .notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
        .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff,
    ]
}

/// Offline detection (F24): wraps NWPathMonitor.
final class NetworkMonitor: @unchecked Sendable {
    static let shared = NetworkMonitor()
    private let monitor = NWPathMonitor()
    private let lock = NSLock()
    private var online = true

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            self.lock.lock(); self.online = (path.status == .satisfied); self.lock.unlock()
        }
        monitor.start(queue: DispatchQueue(label: "ToMP3.network"))
    }
    var isOnline: Bool { lock.lock(); defer { lock.unlock() }; return online }
}

/// Disk cache in Caches/ToMP3 with per-entry TTL (based on file modification date).
struct DiskCache: Sendable {
    let directory: URL

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ToMP3", isDirectory: true)
        self.directory = base
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    private func fileURL(_ key: String) -> URL {
        let safe = key.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == "." ? String($0) : "_" }.joined()
        let name = safe.count > 120 ? String(safe.prefix(100)) + "-\(abs(key.hashValue))" : safe
        return directory.appendingPathComponent(name)
    }

    func get(_ key: String, ttl: TimeInterval) -> Data? {
        let url = fileURL(key)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let date = attrs[.modificationDate] as? Date,
              Date().timeIntervalSince(date) <= ttl,
              let data = try? Data(contentsOf: url) else { return nil }
        return data
    }

    func set(_ key: String, data: Data) {
        try? data.write(to: fileURL(key), options: .atomic)
    }

    func clear() { try? FileManager.default.removeItem(at: directory) }
}
