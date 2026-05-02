// EventQueue: persists Living lifecycle events to a JSONL file under
// ~/Library/Application Support/Living/, then flushes them to the cloud over
// HTTPS via NumenClient. Order is preserved across crashes/restarts.
//
// JSONL is intentionally chosen over SQLite for spike scope: easier to inspect
// by hand, no schema migrations, append-only fits the access pattern.

import Foundation

public protocol EventSink: AnyObject {
    /// Sends a single event. Throws on transport failure (signalling the queue
    /// to leave the event in place and try again later).
    func send(_ event: LivingEvent) async throws
}

extension NumenClient: EventSink {
    public func send(_ event: LivingEvent) async throws {
        try await postEvent(taskId: event.taskId, event: event)
    }
}

public final class EventQueue: @unchecked Sendable {
    public let storeURL: URL
    private let sink: EventSink
    private let fm: FileManager
    private let queue = DispatchQueue(label: "living.eventqueue")
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(storeURL: URL, sink: EventSink, fileManager: FileManager = .default) {
        self.storeURL = storeURL
        self.sink = sink
        self.fm = fileManager
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec

        // Ensure parent dir exists.
        let dir = storeURL.deletingLastPathComponent()
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    /// Enqueues an event. Always succeeds (best-effort persistence to disk).
    public func enqueue(_ event: LivingEvent) {
        queue.sync {
            do {
                let line = try encoder.encode(event) + Data([0x0A])
                if !fm.fileExists(atPath: storeURL.path) {
                    fm.createFile(atPath: storeURL.path, contents: line)
                } else {
                    let h = try FileHandle(forWritingTo: storeURL)
                    try h.seekToEnd()
                    try h.write(contentsOf: line)
                    try h.close()
                }
            } catch {
                // Swallow: event log is best-effort. In a real product we'd
                // surface this via telemetry.
            }
        }
    }

    /// Returns currently pending events in order.
    public func pending() -> [LivingEvent] {
        queue.sync {
            guard fm.fileExists(atPath: storeURL.path) else { return [] }
            guard let data = try? Data(contentsOf: storeURL) else { return [] }
            var out: [LivingEvent] = []
            for line in data.split(separator: 0x0A, omittingEmptySubsequences: true) {
                if let ev = try? decoder.decode(LivingEvent.self, from: Data(line)) {
                    out.append(ev)
                }
            }
            return out
        }
    }

    /// Drains the queue to the sink in order. Stops on first transport error
    /// and leaves the rest in the file for the next flush. Returns the number
    /// flushed.
    @discardableResult
    public func flush() async -> Int {
        let items = pending()
        var flushed = 0
        for ev in items {
            do {
                try await sink.send(ev)
                flushed += 1
            } catch {
                break
            }
        }
        // Rewrite the file with whatever didn't flush.
        let remaining = Array(items.dropFirst(flushed))
        await rewrite(remaining)
        return flushed
    }

    private func rewrite(_ events: [LivingEvent]) async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            queue.async {
                if events.isEmpty {
                    try? self.fm.removeItem(at: self.storeURL)
                    cont.resume()
                    return
                }
                var data = Data()
                for ev in events {
                    if let line = try? self.encoder.encode(ev) {
                        data.append(line)
                        data.append(0x0A)
                    }
                }
                try? data.write(to: self.storeURL)
                cont.resume()
            }
        }
    }
}

/// In-memory test sink that records sends and can be configured to fail the
/// next N attempts.
public final class RecordingEventSink: EventSink, @unchecked Sendable {
    public var sent: [LivingEvent] = []
    public var failCount: Int = 0
    public init() {}
    public func send(_ event: LivingEvent) async throws {
        if failCount > 0 {
            failCount -= 1
            throw NumenClientError.offline
        }
        sent.append(event)
    }
}
