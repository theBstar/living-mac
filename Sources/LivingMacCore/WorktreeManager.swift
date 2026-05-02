// WorktreeManager: provisions, lists, archives, and reaps git worktrees on disk
// at ~/wt/<org_id>/<task_id>-<slug>.
//
// Conceptually mirrored from Emdash's `core/workspaces/workspace-lifecycle-service.ts`
// + `core/git/repository-service.ts`, but Swift-native and pared down to the
// spike's needs.

import Foundation

public protocol WorktreeStore: AnyObject {
    func upsert(_ wt: Worktree)
    func remove(id: String)
    func get(id: String) -> Worktree?
    func all() -> [Worktree]
}

public final class InMemoryWorktreeStore: WorktreeStore {
    private var byId: [String: Worktree] = [:]
    public init() {}
    public func upsert(_ wt: Worktree) { byId[wt.id] = wt }
    public func remove(id: String) { byId.removeValue(forKey: id) }
    public func get(id: String) -> Worktree? { byId[id] }
    public func all() -> [Worktree] { Array(byId.values) }
}

public protocol ProcessProbe: AnyObject {
    /// Returns true if a process with this pid is currently alive.
    func isAlive(_ pid: Int32) -> Bool
}

public final class SystemProcessProbe: ProcessProbe {
    public init() {}
    public func isAlive(_ pid: Int32) -> Bool {
        // kill(pid, 0) returns 0 if the process exists and we can signal it.
        return kill(pid, 0) == 0
    }
}

public enum WorktreeError: Error, Equatable {
    case diskCapExceeded(usedBytes: UInt64, capBytes: UInt64)
    case gitFailed(String)
    case alreadyExists(String)
    case notFound(String)
}

public struct WorktreeManagerConfig {
    public var rootDir: URL          // typically ~/wt
    public var repoRoot: URL         // the host repo where `git worktree add` runs
    public var diskCapBytes: UInt64  // default 20 GB
    public var ttlSeconds: TimeInterval

    public init(
        rootDir: URL,
        repoRoot: URL,
        diskCapBytes: UInt64 = 20 * 1024 * 1024 * 1024,
        ttlSeconds: TimeInterval = 7 * 24 * 60 * 60
    ) {
        self.rootDir = rootDir
        self.repoRoot = repoRoot
        self.diskCapBytes = diskCapBytes
        self.ttlSeconds = ttlSeconds
    }
}

public final class WorktreeManager {
    public let config: WorktreeManagerConfig
    private let git: GitRunning
    private let store: WorktreeStore
    private let fm: FileManager
    private let probe: ProcessProbe
    private let now: () -> Date

    public init(
        config: WorktreeManagerConfig,
        git: GitRunning = SystemGitRunner(),
        store: WorktreeStore = InMemoryWorktreeStore(),
        fileManager: FileManager = .default,
        probe: ProcessProbe = SystemProcessProbe(),
        now: @escaping () -> Date = Date.init
    ) {
        self.config = config
        self.git = git
        self.store = store
        self.fm = fileManager
        self.probe = probe
        self.now = now
    }

    /// Creates a new worktree at ~/wt/<org_id>/<task_id>-<slug>. Picks a unique
    /// branch name; if `agent/<slug>` is taken, falls back to `agent/<slug>-2`,
    /// `agent/<slug>-3`, ...
    @discardableResult
    public func provision(taskId: String, orgId: String, slug: String) throws -> Worktree {
        let used = try currentDiskUsage()
        if used >= config.diskCapBytes {
            throw WorktreeError.diskCapExceeded(usedBytes: used, capBytes: config.diskCapBytes)
        }

        let dirName = "\(taskId)-\(slug)"
        let orgDir = config.rootDir.appendingPathComponent(orgId)
        let path = orgDir.appendingPathComponent(dirName)

        if fm.fileExists(atPath: path.path) {
            throw WorktreeError.alreadyExists(path.path)
        }

        try fm.createDirectory(at: orgDir, withIntermediateDirectories: true)

        let branch = try pickAvailableBranch(slug: slug)

        do {
            _ = try git.run(
                ["worktree", "add", "-b", branch, path.path],
                cwd: config.repoRoot.path
            )
        } catch let err as GitError {
            throw WorktreeError.gitFailed(err.stderr)
        }

        let wt = Worktree(
            id: taskId,
            taskId: taskId,
            orgId: orgId,
            slug: slug,
            path: path.path,
            branch: branch,
            state: .ready,
            createdAt: now()
        )
        store.upsert(wt)
        return wt
    }

    private func pickAvailableBranch(slug: String) throws -> String {
        // Try `agent/<slug>` first, then `agent/<slug>-2`, `-3`, ...
        let base = "agent/\(slug)"
        var attempt = 1
        while true {
            let candidate = attempt == 1 ? base : "\(base)-\(attempt)"
            do {
                _ = try git.run(["rev-parse", "--verify", candidate], cwd: config.repoRoot.path)
                // Existed; try the next suffix.
                attempt += 1
                if attempt > 100 {
                    throw WorktreeError.gitFailed("unable to find unused branch suffix for \(slug)")
                }
            } catch is GitError {
                return candidate
            }
        }
    }

    /// Marks a worktree archived in the store and removes it via `git worktree
    /// remove`. The directory is also force-removed if git complains.
    public func archive(id: String) throws {
        guard let wt = store.get(id: id) else { throw WorktreeError.notFound(id) }
        do {
            _ = try git.run(["worktree", "remove", "--force", wt.path], cwd: config.repoRoot.path)
        } catch {
            // Fall through to filesystem-level cleanup below.
        }
        if fm.fileExists(atPath: wt.path) {
            try? fm.removeItem(atPath: wt.path)
        }
        var updated = wt
        updated.state = .archived
        updated.archivedAt = now()
        store.upsert(updated)
    }

    public func list() -> [Worktree] {
        store.all().sorted { $0.createdAt > $1.createdAt }
    }

    /// Reconciliation pass. Run on app launch.
    /// 1. Any worktree in store with a stale pid (process gone) and state
    ///    `running` is archived.
    /// 2. Any directory on disk under rootDir with no matching store entry is
    ///    archived (git worktree prune + rm -rf).
    /// 3. Any worktree with `state = .archived` and archivedAt older than TTL
    ///    is removed from the store + disk.
    public func reconcile() throws {
        // 1: dead-pid cleanup
        for wt in store.all() where wt.state == .running {
            if let pid = wt.pid, !probe.isAlive(pid) {
                try? archive(id: wt.id)
            }
        }

        // 2: orphan dirs
        if fm.fileExists(atPath: config.rootDir.path) {
            let knownPaths = Set(store.all().map { $0.path })
            let orgs = (try? fm.contentsOfDirectory(atPath: config.rootDir.path)) ?? []
            for org in orgs {
                let orgPath = config.rootDir.appendingPathComponent(org)
                let entries = (try? fm.contentsOfDirectory(atPath: orgPath.path)) ?? []
                for entry in entries {
                    let p = orgPath.appendingPathComponent(entry).path
                    if !knownPaths.contains(p) {
                        // Best effort: prune via git, then remove dir.
                        _ = try? git.run(["worktree", "prune"], cwd: config.repoRoot.path)
                        try? fm.removeItem(atPath: p)
                    }
                }
            }
        }

        // 3: TTL cleanup of archived
        let cutoff = now().addingTimeInterval(-config.ttlSeconds)
        for wt in store.all() where wt.state == .archived {
            if let archivedAt = wt.archivedAt, archivedAt < cutoff {
                if fm.fileExists(atPath: wt.path) {
                    try? fm.removeItem(atPath: wt.path)
                }
                store.remove(id: wt.id)
            }
        }
    }

    /// Sums the on-disk size under rootDir. Cheap recursive walk.
    public func currentDiskUsage() throws -> UInt64 {
        guard fm.fileExists(atPath: config.rootDir.path) else { return 0 }
        let url = config.rootDir
        var total: UInt64 = 0
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: []
        ) else { return 0 }
        for case let f as URL in enumerator {
            let v = try? f.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if v?.isRegularFile == true {
                total += UInt64(v?.fileSize ?? 0)
            }
        }
        return total
    }
}
