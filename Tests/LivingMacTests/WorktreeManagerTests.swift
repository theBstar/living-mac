import XCTest
@testable import LivingMacCore

final class WorktreeManagerTests: XCTestCase {
    var tmp: URL!
    var rootDir: URL!
    var repoRoot: URL!
    var project: Project!

    override func setUp() {
        tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("livingmac-tests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        rootDir = tmp.appendingPathComponent("wt")
        repoRoot = tmp.appendingPathComponent("repo")
        try? FileManager.default.createDirectory(at: repoRoot, withIntermediateDirectories: true)
        project = Project(id: "p1", name: "repo", path: repoRoot, defaultBranch: "main")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tmp)
    }

    private func makeManager(
        git: FakeGitRunner = FakeGitRunner(),
        store: WorktreeStore = InMemoryWorktreeStore(),
        probe: ProcessProbe = AlwaysDeadProbe(),
        capBytes: UInt64 = 20 * 1024 * 1024 * 1024,
        ttl: TimeInterval = 7 * 24 * 60 * 60,
        now: @escaping () -> Date = Date.init
    ) -> WorktreeManager {
        WorktreeManager(
            config: WorktreeManagerConfig(rootDir: rootDir, diskCapBytes: capBytes, ttlSeconds: ttl),
            git: git,
            store: store,
            probe: probe,
            now: now
        )
    }

    func testProvisionHappyPath() throws {
        let git = FakeGitRunner()
        // rev-parse fails for unknown branch -> path is open.
        git.errorByCommand["rev-parse"] = GitError(exitCode: 128, stderr: "unknown")
        let mgr = makeManager(git: git)

        let wt = try mgr.provision(taskId: "t1", project: project, slug: "fix-the-thing")

        XCTAssertEqual(wt.branch, "living/fix-the-thing")
        XCTAssertEqual(wt.state, .ready)
        XCTAssertEqual(wt.projectId, "p1")
        XCTAssertEqual(wt.repoRoot, repoRoot.path)
        XCTAssertTrue(wt.path.hasSuffix("p1/t1-fix-the-thing"))
        // Verify git was actually called with worktree add against the project repo.
        XCTAssertTrue(git.invocations.contains {
            $0.args.first == "worktree" && $0.args.contains("add") && $0.cwd == self.repoRoot.path
        })
    }

    func testBranchCollisionRecoversWithSuffix() throws {
        let custom = CountingGitRunner(existing: ["living/foo", "living/foo-2"])
        let mgr = WorktreeManager(
            config: WorktreeManagerConfig(rootDir: rootDir),
            git: custom,
            store: InMemoryWorktreeStore(),
            probe: AlwaysDeadProbe()
        )
        let wt = try mgr.provision(taskId: "t1", project: project, slug: "foo")
        XCTAssertEqual(wt.branch, "living/foo-3")
    }

    func testProvisionFailsOnDiskCap() throws {
        // Pre-create rootDir with a chunky file to exceed cap.
        try FileManager.default.createDirectory(at: rootDir, withIntermediateDirectories: true)
        let big = rootDir.appendingPathComponent("big.bin")
        try Data(repeating: 0, count: 1024).write(to: big)

        let mgr = makeManager(capBytes: 100)  // 100 bytes cap

        XCTAssertThrowsError(try mgr.provision(taskId: "t1", project: project, slug: "x")) { err in
            guard case WorktreeError.diskCapExceeded = err else {
                return XCTFail("expected diskCapExceeded, got \(err)")
            }
        }
    }

    func testProvisionFailsWhenPathExists() throws {
        let path = rootDir.appendingPathComponent("p1").appendingPathComponent("t1-x")
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        let git = FakeGitRunner()
        git.errorByCommand["rev-parse"] = GitError(exitCode: 128, stderr: "unknown")
        let mgr = makeManager(git: git)

        XCTAssertThrowsError(try mgr.provision(taskId: "t1", project: project, slug: "x")) { err in
            guard case WorktreeError.alreadyExists = err else {
                return XCTFail("expected alreadyExists, got \(err)")
            }
        }
    }

    func testReconcileArchivesOrphanWithDeadPid() throws {
        let store = InMemoryWorktreeStore()
        let path = rootDir.appendingPathComponent("p1").appendingPathComponent("t1-x")
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        let wt = Worktree(id: "t1", taskId: "t1", projectId: "p1", orgId: "", slug: "x", path: path.path,
                          repoRoot: repoRoot.path, branch: "living/x", state: .running, pid: 999999)
        store.upsert(wt)
        let mgr = makeManager(store: store, probe: AlwaysDeadProbe())

        try mgr.reconcile()

        XCTAssertEqual(store.get(id: "t1")?.state, .archived)
    }

    func testReconcileLeavesAliveProcessRunning() throws {
        let store = InMemoryWorktreeStore()
        let path = rootDir.appendingPathComponent("p1").appendingPathComponent("t1-x")
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        let wt = Worktree(id: "t1", taskId: "t1", projectId: "p1", orgId: "", slug: "x", path: path.path,
                          repoRoot: repoRoot.path, branch: "living/x", state: .running, pid: 1)
        store.upsert(wt)
        let mgr = makeManager(store: store, probe: AlwaysAliveProbe())

        try mgr.reconcile()

        XCTAssertEqual(store.get(id: "t1")?.state, .running)
    }

    func testReconcileRemovesOrphanDirectoryNotInStore() throws {
        let orphan = rootDir.appendingPathComponent("p1").appendingPathComponent("ghost-task")
        try FileManager.default.createDirectory(at: orphan, withIntermediateDirectories: true)
        let mgr = makeManager()

        try mgr.reconcile()

        XCTAssertFalse(FileManager.default.fileExists(atPath: orphan.path))
    }

    func testTTLCleanupRemovesOldArchivedWorktrees() throws {
        let store = InMemoryWorktreeStore()
        let oldPath = rootDir.appendingPathComponent("p1").appendingPathComponent("old")
        try FileManager.default.createDirectory(at: oldPath, withIntermediateDirectories: true)
        let now = Date()
        let oldWt = Worktree(
            id: "old", taskId: "old", projectId: "p1", orgId: "", slug: "x",
            path: oldPath.path, repoRoot: repoRoot.path, branch: "living/x",
            state: .archived, archivedAt: now.addingTimeInterval(-8 * 24 * 3600)
        )
        store.upsert(oldWt)

        let mgr = makeManager(store: store, ttl: 7 * 24 * 3600, now: { now })
        try mgr.reconcile()

        XCTAssertNil(store.get(id: "old"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldPath.path))
    }

    func testArchiveRunsGitWorktreeRemove() throws {
        let store = InMemoryWorktreeStore()
        let git = FakeGitRunner()
        let path = rootDir.appendingPathComponent("p1").appendingPathComponent("t1-x")
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        store.upsert(Worktree(id: "t1", taskId: "t1", projectId: "p1", orgId: "", slug: "x",
                              path: path.path, repoRoot: repoRoot.path,
                              branch: "living/x", state: .ready))
        let mgr = makeManager(git: git, store: store)

        try mgr.archive(id: "t1")

        XCTAssertEqual(store.get(id: "t1")?.state, .archived)
        XCTAssertTrue(git.invocations.contains {
            $0.args.first == "worktree" && $0.args.contains("remove") && $0.cwd == self.repoRoot.path
        })
    }

    func testArchiveUnknownIdThrows() {
        let mgr = makeManager()
        XCTAssertThrowsError(try mgr.archive(id: "nope")) { err in
            guard case WorktreeError.notFound = err else {
                return XCTFail("expected notFound")
            }
        }
    }
}

// MARK: - Helpers

final class AlwaysDeadProbe: ProcessProbe {
    func isAlive(_ pid: Int32) -> Bool { false }
}
final class AlwaysAliveProbe: ProcessProbe {
    func isAlive(_ pid: Int32) -> Bool { true }
}

/// GitRunning that pretends a configured set of branches already exist for
/// rev-parse, and succeeds on every other command.
final class CountingGitRunner: GitRunning {
    var existing: Set<String>
    init(existing: [String]) { self.existing = Set(existing) }
    func run(_ args: [String], cwd: String?) throws -> String {
        if args.first == "rev-parse" && args.count >= 3 {
            let branch = args[2]
            if existing.contains(branch) {
                return ""  // exists -> no throw
            } else {
                throw GitError(exitCode: 128, stderr: "unknown")
            }
        }
        return ""
    }
}
