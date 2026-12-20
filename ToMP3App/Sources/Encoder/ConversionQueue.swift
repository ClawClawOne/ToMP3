import Foundation

struct ConversionJob: Identifiable, Sendable {
    var id: UUID = UUID()
    var src: URL
    var dst: URL
    var quality: AudioQuality
    /// Pre-built ID3 block (see ID3Writing) to prepend; nil = none.
    var id3Prefix: Data?
    /// Source duration in seconds, used to weight the global progress.
    var duration: TimeInterval
    var corruption: CorruptionPolicy = .fail
}

enum ConversionJobState: Sendable, Equatable {
    case pending
    case running(progress: Double)
    case done
    case failed(String)
    case cancelled
}

struct ConversionQueueSnapshot: Sendable {
    var states: [UUID: ConversionJobState]
    /// 0...1 weighted by duration.
    var overallProgress: Double
    var isRunning: Bool
    var succeeded: Int
    var failed: Int
    var cancelled: Int
}

actor ConversionQueue {
    private let encoder: any MP3PrefixEncoding
    private let maxWorkers: Int
    private var jobs: [UUID: ConversionJob] = [:]
    private var order: [UUID] = []
    private var states: [UUID: ConversionJobState] = [:]
    private var tasks: [UUID: Task<Void, Never>] = [:]
    private var subscribers: [UUID: AsyncStream<ConversionQueueSnapshot>.Continuation] = [:]
    private var idleWaiters: [CheckedContinuation<Void, Never>] = []

    init(encoder: any MP3PrefixEncoding = MP3Encoder(),
         maxWorkers: Int = max(1, ProcessInfo.processInfo.activeProcessorCount / 2)) {
        self.encoder = encoder
        self.maxWorkers = max(1, maxWorkers)
    }

    // MARK: Public API

    func enqueue(_ newJobs: [ConversionJob]) {
        for j in newJobs {
            jobs[j.id] = j; order.append(j.id); states[j.id] = .pending
        }
        pump(); publish()
    }

    /// Cancels running and pending jobs.
    func cancelAll() {
        for (id, st) in states where st == .pending { states[id] = .cancelled }
        for (id, t) in tasks { t.cancel(); _ = id }
        publish(); checkIdle()
    }

    func cancel(_ id: UUID) {
        if states[id] == .pending { states[id] = .cancelled; publish(); checkIdle() }
        else { tasks[id]?.cancel() }
    }

    /// Re-queues failed (and cancelled) jobs.
    func retryFailed() {
        for id in order {
            switch states[id] {
            case .failed?, .cancelled?: states[id] = .pending
            default: break
            }
        }
        pump(); publish()
    }

    func snapshot() -> ConversionQueueSnapshot {
        var weightSum = 0.0, acc = 0.0
        var ok = 0, ko = 0, ca = 0
        for id in order {
            let w = max(jobs[id]?.duration ?? 1, 1)
            weightSum += w
            switch states[id] ?? .pending {
            case .pending: break
            case .running(let p): acc += w * p
            case .done: acc += w; ok += 1
            case .failed: acc += w; ko += 1
            case .cancelled: acc += w; ca += 1
            }
        }
        return ConversionQueueSnapshot(states: states,
                                       overallProgress: weightSum > 0 ? acc / weightSum : 0,
                                       isRunning: !tasks.isEmpty || states.values.contains(.pending),
                                       succeeded: ok, failed: ko, cancelled: ca)
    }

    /// Stream of snapshots on every change (finishes never; cancel iteration to unsubscribe).
    func updates() -> AsyncStream<ConversionQueueSnapshot> {
        let key = UUID()
        return AsyncStream { cont in
            subscribers[key] = cont
            cont.yield(snapshot())
            cont.onTermination = { [weak self] _ in
                Task { await self?.removeSubscriber(key) }
            }
        }
    }

    /// Suspends until no job is running or pending.
    func waitUntilIdle() async {
        if !snapshot().isRunning { return }
        await withCheckedContinuation { idleWaiters.append($0) }
    }

    /// Clears finished jobs (call when idle).
    func reset() {
        guard tasks.isEmpty else { return }
        jobs = [:]; order = []; states = [:]; publish(); checkIdle()
    }

    // MARK: Internals

    private func removeSubscriber(_ k: UUID) { subscribers[k] = nil }

    private func publish() {
        let s = snapshot()
        for c in subscribers.values { c.yield(s) }
    }

    private func checkIdle() {
        if tasks.isEmpty && !states.values.contains(.pending) {
            let w = idleWaiters; idleWaiters = []
            for c in w { c.resume() }
        }
    }

    private func pump() {
        while tasks.count < maxWorkers,
              let id = order.first(where: { states[$0] == .pending && tasks[$0] == nil }),
              let job = jobs[id] {
            states[id] = .running(progress: 0)
            tasks[id] = Task { [encoder] in
                var result: ConversionJobState = .done
                do {
                    try await encoder.encode(src: job.src, dst: job.dst, quality: job.quality,
                                             id3Prefix: job.id3Prefix,
                                             corruption: job.corruption) { p in
                        Task { await self.setProgress(id, p) }
                    }
                } catch is CancellationError {
                    result = .cancelled
                } catch {
                    result = .failed(error.localizedDescription)
                }
                await self.finish(id, result)
            }
        }
    }

    private func setProgress(_ id: UUID, _ p: Double) {
        if case .running = states[id] {
            states[id] = .running(progress: p); publish()
        }
    }

    private func finish(_ id: UUID, _ result: ConversionJobState) {
        tasks[id] = nil
        states[id] = result
        pump(); publish(); checkIdle()
    }
}
