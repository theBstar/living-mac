// GitOpQueue: serializes concurrent git operations on the same repository
// path. Two parallel local-merge operations against the same repoRoot would
// race each other (switch + merge + commit are not atomic); this queue makes
// each per-repo workflow run-to-completion before the next starts.
//
// Per-repo serialization mirrors emdash's `gitOpQueue` pattern in
// `worktree-service.ts`. We key by the absolute repo root path so different
// projects can still progress in parallel.

import Foundation

public actor GitOpQueue {
    private var queues: [String: Task<Void, Never>] = [:]

    public init() {}

    /// Run `body` exclusively for the given repo path. If another caller
    /// already holds the queue for this path, waits its turn first. Errors
    /// thrown by `body` propagate to the caller without disturbing other
    /// queue entries.
    public func run<T>(repo: String, _ body: @Sendable @escaping () async throws -> T) async throws -> T {
        let previous = queues[repo]

        // Capture the result via a continuation so the error from body
        // surfaces to *this* caller, not the next queue entry.
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, Error>) in
            let task = Task { [previous] in
                if let previous = previous {
                    _ = await previous.value
                }
                do {
                    let value = try await body()
                    continuation.resume(returning: value)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
            // Track the void-shape continuation so the next caller waits on
            // task completion regardless of success/failure of body.
            let voidWrapper = Task<Void, Never> { _ = await task.value }
            queues[repo] = voidWrapper
        }
    }
}
