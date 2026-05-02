import XCTest
@testable import LivingMacCore

final class EventQueueTests: XCTestCase {
    var tmpDir: URL!
    var storeURL: URL!

    override func setUp() {
        tmpDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("eq-tests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        storeURL = tmpDir.appendingPathComponent("events.jsonl")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tmpDir)
    }

    func testEnqueuePersistsToDisk() {
        let sink = RecordingEventSink()
        let q = EventQueue(storeURL: storeURL, sink: sink)
        q.enqueue(LivingEvent(taskId: "t1", kind: .sessionStart))
        q.enqueue(LivingEvent(taskId: "t1", kind: .agentIntervention))

        let pending = q.pending()
        XCTAssertEqual(pending.count, 2)
        XCTAssertEqual(pending[0].kind, .sessionStart)
        XCTAssertEqual(pending[1].kind, .agentIntervention)
    }

    func testFlushDrainsToSinkInOrder() async {
        let sink = RecordingEventSink()
        let q = EventQueue(storeURL: storeURL, sink: sink)
        q.enqueue(LivingEvent(taskId: "t1", kind: .worktreeSpawn))
        q.enqueue(LivingEvent(taskId: "t1", kind: .sessionStart))
        q.enqueue(LivingEvent(taskId: "t1", kind: .sessionComplete))

        let count = await q.flush()

        XCTAssertEqual(count, 3)
        XCTAssertEqual(sink.sent.map { $0.kind }, [.worktreeSpawn, .sessionStart, .sessionComplete])
        XCTAssertEqual(q.pending().count, 0)
    }

    func testFlushStopsOnFailureAndKeepsRemaining() async {
        let sink = RecordingEventSink()
        sink.failCount = 1  // first send fails, then queue stops
        let q = EventQueue(storeURL: storeURL, sink: sink)
        q.enqueue(LivingEvent(taskId: "t1", kind: .worktreeSpawn))
        q.enqueue(LivingEvent(taskId: "t1", kind: .sessionStart))

        let flushed = await q.flush()

        XCTAssertEqual(flushed, 0)
        XCTAssertEqual(sink.sent.count, 0)
        XCTAssertEqual(q.pending().count, 2)
    }

    func testReplayAfterReconnect() async {
        let sink = RecordingEventSink()
        sink.failCount = 2
        let q = EventQueue(storeURL: storeURL, sink: sink)
        q.enqueue(LivingEvent(taskId: "t1", kind: .worktreeSpawn))
        q.enqueue(LivingEvent(taskId: "t1", kind: .sessionStart))

        // Disconnected: flush fails, both events stay on disk.
        _ = await q.flush()
        XCTAssertEqual(q.pending().count, 2)

        // Reconnect: clear failures, flush succeeds in order.
        sink.failCount = 0
        let flushed = await q.flush()
        XCTAssertEqual(flushed, 2)
        XCTAssertEqual(sink.sent.map { $0.kind }, [.worktreeSpawn, .sessionStart])
    }

    func testPersistenceAcrossInstances() {
        let sink = RecordingEventSink()
        do {
            let q = EventQueue(storeURL: storeURL, sink: sink)
            q.enqueue(LivingEvent(taskId: "t1", kind: .sessionStart))
        }
        // New instance reads the same file.
        let q2 = EventQueue(storeURL: storeURL, sink: sink)
        let pending = q2.pending()
        XCTAssertEqual(pending.count, 1)
        XCTAssertEqual(pending[0].kind, .sessionStart)
    }

    func testPendingOnEmptyStoreReturnsEmpty() {
        let sink = RecordingEventSink()
        let q = EventQueue(storeURL: storeURL, sink: sink)
        XCTAssertEqual(q.pending().count, 0)
    }
}
