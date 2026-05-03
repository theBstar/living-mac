import XCTest
@testable import LivingMacCore

@MainActor
final class MergeServiceTests: XCTestCase {

    // MARK: - Test fixtures

    private func makeWorktree(path: String = "/tmp/wt", repo: String = "/tmp/repo") -> Worktree {
        Worktree(
            id: "task-1",
            taskId: "task-1",
            projectId: "p1",
            orgId: "o1",
            slug: "test",
            path: path,
            repoRoot: repo,
            branch: "living/test"
        )
    }

    // MARK: - parseRemoteURL

    func test_parseRemoteURL_https() {
        let r = MergeService.parseRemoteURL("https://github.com/theBstar/numen.team")
        XCTAssertEqual(r?.owner, "theBstar")
        XCTAssertEqual(r?.repo, "numen.team")
    }

    func test_parseRemoteURL_https_with_dotgit() {
        let r = MergeService.parseRemoteURL("https://github.com/theBstar/numen.team.git")
        XCTAssertEqual(r?.owner, "theBstar")
        XCTAssertEqual(r?.repo, "numen.team")
    }

    func test_parseRemoteURL_ssh_shorthand() {
        let r = MergeService.parseRemoteURL("git@github.com:theBstar/living-mac.git")
        XCTAssertEqual(r?.owner, "theBstar")
        XCTAssertEqual(r?.repo, "living-mac")
    }

    func test_parseRemoteURL_garbage_returns_nil() {
        XCTAssertNil(MergeService.parseRemoteURL("not-a-url"))
    }

    // MARK: - parsePrNumber

    func test_parsePrNumber_extracts_trailing_int() {
        XCTAssertEqual(MergeService.parsePrNumber(from: "https://github.com/o/r/pull/42"), 42)
    }

    func test_parsePrNumber_returns_nil_when_non_numeric() {
        XCTAssertNil(MergeService.parsePrNumber(from: "https://github.com/o/r/pull/foo"))
    }

    // MARK: - checkGhAuth

    func test_checkGhAuth_authenticated_parses_user_and_host() async {
        let runner = FakeCommandRunner()
        runner.responseByCommand["gh auth status"] = CommandResult(
            stdout: "",
            stderr: "github.com\n  ✓ Logged in to github.com account theBstar (keyring)",
            exitCode: 0
        )
        let svc = MergeService(commands: runner)
        let state = await svc.checkGhAuth()
        if case .authenticated(let host, let user) = state {
            XCTAssertEqual(host, "github.com")
            XCTAssertEqual(user, "theBstar")
        } else {
            XCTFail("expected authenticated, got \(state)")
        }
    }

    func test_checkGhAuth_authenticated_older_format() async {
        let runner = FakeCommandRunner()
        runner.responseByCommand["gh auth status"] = CommandResult(
            stdout: "Logged in to github.com as theBstar (oauth_token)",
            stderr: "",
            exitCode: 0
        )
        let svc = MergeService(commands: runner)
        let state = await svc.checkGhAuth()
        if case .authenticated(let host, let user) = state {
            XCTAssertEqual(host, "github.com")
            XCTAssertEqual(user, "theBstar")
        } else {
            XCTFail("expected authenticated, got \(state)")
        }
    }

    func test_checkGhAuth_needsLogin_when_gh_exits_nonzero() async {
        let runner = FakeCommandRunner()
        runner.errorByCommand["gh auth status"] = CommandError(
            executable: "gh",
            args: ["auth", "status"],
            exitCode: 1,
            stdout: "",
            stderr: "You are not logged into any GitHub hosts."
        )
        let svc = MergeService(commands: runner)
        let state = await svc.checkGhAuth()
        XCTAssertEqual(state, .needsLogin)
    }

    func test_checkGhAuth_needsLogin_when_gh_missing() async {
        let runner = FakeCommandRunner()
        runner.errorByCommand["gh auth status"] = CommandError(
            executable: "gh", args: ["auth", "status"],
            exitCode: 127, stdout: "", stderr: "env: gh: No such file or directory"
        )
        let svc = MergeService(commands: runner)
        let result = await svc.checkGhAuth()
        XCTAssertEqual(result, .needsLogin)
    }

    // MARK: - createPullRequest

    func test_createPullRequest_passes_correct_args_and_pipes_body() async throws {
        let runner = FakeCommandRunner()
        runner.responseByCommand["git remote"] = CommandResult(
            stdout: "git@github.com:theBstar/living-mac.git\n", stderr: "", exitCode: 0
        )
        runner.responseByCommand["gh pr create"] = CommandResult(
            stdout: "https://github.com/theBstar/living-mac/pull/7\n", stderr: "", exitCode: 0
        )
        runner.responseByCommand["git rev-parse"] = CommandResult(
            stdout: "deadbee\n", stderr: "", exitCode: 0
        )
        let svc = MergeService(commands: runner)
        let ref = try await svc.createPullRequest(
            worktree: makeWorktree(),
            baseBranch: "main",
            title: "Add ship tab",
            body: "## Summary\nbody",
            draft: false
        )
        XCTAssertEqual(ref.number, 7)
        XCTAssertEqual(ref.url, "https://github.com/theBstar/living-mac/pull/7")
        XCTAssertEqual(ref.headSha, "deadbee")

        let creates = runner.invocations.filter {
            $0.executable == "gh" && $0.args.starts(with: ["pr", "create"])
        }
        XCTAssertEqual(creates.count, 1)
        let invocation = creates[0]
        XCTAssertEqual(invocation.cwd, "/tmp/wt")
        XCTAssertTrue(invocation.args.contains("--base"))
        XCTAssertTrue(invocation.args.contains("main"))
        XCTAssertTrue(invocation.args.contains("--head"))
        XCTAssertTrue(invocation.args.contains("living/test"))
        XCTAssertTrue(invocation.args.contains("--repo"))
        XCTAssertTrue(invocation.args.contains("theBstar/living-mac"))
        XCTAssertTrue(invocation.args.contains("--body-file"))
        XCTAssertTrue(invocation.args.contains("-"))
        XCTAssertFalse(invocation.args.contains("--draft"))
        XCTAssertEqual(invocation.stdin, "## Summary\nbody")
    }

    func test_createPullRequest_draft_passes_flag() async throws {
        let runner = FakeCommandRunner()
        runner.responseByCommand["git remote"] = CommandResult(
            stdout: "https://github.com/o/r.git", stderr: "", exitCode: 0
        )
        runner.responseByCommand["gh pr create"] = CommandResult(
            stdout: "https://github.com/o/r/pull/9", stderr: "", exitCode: 0
        )
        runner.responseByCommand["git rev-parse"] = CommandResult(
            stdout: "abc1234", stderr: "", exitCode: 0
        )
        let svc = MergeService(commands: runner)
        _ = try await svc.createPullRequest(
            worktree: makeWorktree(),
            baseBranch: "develop",
            title: "x",
            body: "y",
            draft: true
        )
        let create = runner.invocations.first { $0.executable == "gh" && $0.args.first == "pr" }
        XCTAssertTrue(create?.args.contains("--draft") == true)
    }

    // MARK: - mergePullRequest

    func test_mergePullRequest_squash() async throws {
        let runner = FakeCommandRunner()
        runner.responseByCommand["gh pr merge"] = CommandResult(stdout: "", stderr: "", exitCode: 0)
        let svc = MergeService(commands: runner)
        try await svc.mergePullRequest(repoSlug: "o/r", prNumber: 5, strategy: .squash)
        let inv = runner.invocations.first { $0.executable == "gh" && $0.args.first == "pr" }
        XCTAssertEqual(inv?.args, ["pr", "merge", "5", "--repo", "o/r", "--squash"])
    }

    func test_mergePullRequest_rebase() async throws {
        let runner = FakeCommandRunner()
        runner.responseByCommand["gh pr merge"] = CommandResult(stdout: "", stderr: "", exitCode: 0)
        let svc = MergeService(commands: runner)
        try await svc.mergePullRequest(repoSlug: "o/r", prNumber: 5, strategy: .rebase)
        let inv = runner.invocations.first { $0.executable == "gh" && $0.args.first == "pr" }
        XCTAssertEqual(inv?.args.last, "--rebase")
    }

    // MARK: - localMerge

    func test_localMerge_squash_runs_correct_sequence() async throws {
        let runner = FakeCommandRunner()
        runner.responseByCommand["git status"] = CommandResult(stdout: "", stderr: "", exitCode: 0)
        runner.responseByCommand["git fetch"] = CommandResult(stdout: "", stderr: "", exitCode: 0)
        runner.responseByCommand["git switch"] = CommandResult(stdout: "", stderr: "", exitCode: 0)
        runner.responseByCommand["git pull"] = CommandResult(stdout: "", stderr: "", exitCode: 0)
        runner.responseByCommand["git merge"] = CommandResult(stdout: "", stderr: "", exitCode: 0)
        runner.responseByCommand["git commit"] = CommandResult(stdout: "", stderr: "", exitCode: 0)
        runner.responseByCommand["git rev-parse"] = CommandResult(stdout: "newhead\n", stderr: "", exitCode: 0)

        let svc = MergeService(commands: runner)
        let sha = try await svc.localMerge(
            worktree: makeWorktree(),
            baseBranch: "main",
            strategy: .squash,
            commitMessage: "ship: feature x"
        )
        XCTAssertEqual(sha, "newhead")

        // Sequence assertion (fetch/switch/pull/merge --squash/commit on repoRoot).
        let cmds = runner.invocations.map { ($0.args.first ?? "", $0.cwd ?? "") }
        XCTAssertEqual(cmds[0].0, "status")
        XCTAssertEqual(cmds[1].0, "fetch")
        XCTAssertEqual(cmds[2].0, "switch")
        XCTAssertEqual(cmds[3].0, "pull")
        XCTAssertEqual(cmds[4].0, "merge")
        XCTAssertEqual(cmds[4].1, "/tmp/repo")
        XCTAssertEqual(cmds[5].0, "commit")
        XCTAssertEqual(cmds[5].1, "/tmp/repo")
        // Verify --squash was passed
        let mergeInv = runner.invocations[4]
        XCTAssertTrue(mergeInv.args.contains("--squash"))
        XCTAssertTrue(mergeInv.args.contains("living/test"))
    }

    func test_localMerge_merge_strategy_uses_no_ff() async throws {
        let runner = FakeCommandRunner()
        runner.responseByCommand["git status"] = CommandResult(stdout: "", stderr: "", exitCode: 0)
        runner.responseByCommand["git fetch"] = CommandResult(stdout: "", stderr: "", exitCode: 0)
        runner.responseByCommand["git switch"] = CommandResult(stdout: "", stderr: "", exitCode: 0)
        runner.responseByCommand["git pull"] = CommandResult(stdout: "", stderr: "", exitCode: 0)
        runner.responseByCommand["git merge"] = CommandResult(stdout: "", stderr: "", exitCode: 0)
        runner.responseByCommand["git rev-parse"] = CommandResult(stdout: "head\n", stderr: "", exitCode: 0)
        let svc = MergeService(commands: runner)
        _ = try await svc.localMerge(
            worktree: makeWorktree(),
            baseBranch: "main",
            strategy: .merge,
            commitMessage: "ship: thing"
        )
        let mergeInv = runner.invocations.first(where: { $0.args.first == "merge" })
        XCTAssertNotNil(mergeInv)
        XCTAssertTrue(mergeInv!.args.contains("--no-ff"))
        // Single merge call (no separate commit step in --no-ff path).
        XCTAssertNil(runner.invocations.first(where: { $0.args.first == "commit" }))
    }

    func test_localMerge_dirty_base_throws() async {
        let runner = FakeCommandRunner()
        runner.responseByCommand["git status"] = CommandResult(
            stdout: " M src/foo.swift\n", stderr: "", exitCode: 0
        )
        let svc = MergeService(commands: runner)
        do {
            _ = try await svc.localMerge(
                worktree: makeWorktree(),
                baseBranch: "main",
                strategy: .squash,
                commitMessage: "x"
            )
            XCTFail("expected dirtyBaseBranch error")
        } catch let err as MergeServiceError {
            switch err {
            case .dirtyBaseBranch: break
            default: XCTFail("got \(err)")
            }
        } catch {
            XCTFail("got non-MergeServiceError: \(error)")
        }
    }

    func test_localMerge_rebase_aborts_on_conflict() async {
        let runner = FakeCommandRunner()
        runner.responseByCommand["git status"] = CommandResult(stdout: "", stderr: "", exitCode: 0)
        runner.responseByCommand["git fetch"] = CommandResult(stdout: "", stderr: "", exitCode: 0)
        runner.responseByCommand["git switch"] = CommandResult(stdout: "", stderr: "", exitCode: 0)
        runner.responseByCommand["git pull"] = CommandResult(stdout: "", stderr: "", exitCode: 0)
        runner.errorByCommand["git rebase"] = CommandError(
            executable: "git",
            args: ["rebase", "main"],
            exitCode: 1,
            stdout: "",
            stderr: "CONFLICT (content): Merge conflict in src/foo.swift"
        )
        let svc = MergeService(commands: runner)
        do {
            _ = try await svc.localMerge(
                worktree: makeWorktree(),
                baseBranch: "main",
                strategy: .rebase,
                commitMessage: "x"
            )
            XCTFail("expected rebaseConflict")
        } catch MergeServiceError.rebaseConflict {
            // expected; verify abort was called
            let abort = runner.invocations.first(where: {
                $0.executable == "git" && $0.args == ["rebase", "--abort"]
            })
            XCTAssertNotNil(abort)
        } catch {
            XCTFail("got \(error)")
        }
    }
}

// MARK: - Codable round-trip for LivingPullRequest

final class LivingPullRequestCodableTests: XCTestCase {

    func test_decodes_backend_snake_case_payload() throws {
        let json = #"""
        {
            "id": "11111111-1111-1111-1111-111111111111",
            "task_id": "22222222-2222-2222-2222-222222222222",
            "org_id": "33333333-3333-3333-3333-333333333333",
            "branch_name": "living/test",
            "base_branch": "main",
            "commit_head_sha": "abc1234",
            "provider": "github",
            "pr_number": 17,
            "pr_url": "https://github.com/o/r/pull/17",
            "pr_state": "open",
            "merge_state_status": "clean",
            "merge_strategy": null,
            "created_at": "2026-05-03T10:00:00Z",
            "updated_at": "2026-05-03T10:01:00Z",
            "merged_at": null
        }
        """#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let pr = try decoder.decode(LivingPullRequest.self, from: Data(json.utf8))
        XCTAssertEqual(pr.branchName, "living/test")
        XCTAssertEqual(pr.baseBranch, "main")
        XCTAssertEqual(pr.provider, .github)
        XCTAssertEqual(pr.prState, .open)
        XCTAssertEqual(pr.mergeStateStatus, .clean)
        XCTAssertEqual(pr.prNumber, 17)
    }

    func test_decodes_local_provider_with_nulls() throws {
        let json = #"""
        {
            "id": "11111111-1111-1111-1111-111111111111",
            "task_id": "22222222-2222-2222-2222-222222222222",
            "org_id": "33333333-3333-3333-3333-333333333333",
            "branch_name": "living/test",
            "base_branch": "main",
            "commit_head_sha": null,
            "provider": "local",
            "pr_number": null,
            "pr_url": null,
            "pr_state": "none",
            "merge_state_status": "unknown",
            "merge_strategy": null,
            "created_at": "2026-05-03T10:00:00Z",
            "updated_at": "2026-05-03T10:00:00Z",
            "merged_at": null
        }
        """#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let pr = try decoder.decode(LivingPullRequest.self, from: Data(json.utf8))
        XCTAssertEqual(pr.provider, .local)
        XCTAssertNil(pr.prNumber)
        XCTAssertEqual(pr.prState, .none)
    }

    func test_decodes_has_hooks_status() throws {
        let json = #"""
        {
            "id": "11111111-1111-1111-1111-111111111111",
            "task_id": "22222222-2222-2222-2222-222222222222",
            "org_id": "33333333-3333-3333-3333-333333333333",
            "branch_name": "x", "base_branch": "main",
            "commit_head_sha": null, "provider": "github",
            "pr_number": 1, "pr_url": "https://x/1",
            "pr_state": "open", "merge_state_status": "has_hooks",
            "merge_strategy": null,
            "created_at": "2026-05-03T10:00:00Z",
            "updated_at": "2026-05-03T10:00:00Z",
            "merged_at": null
        }
        """#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let pr = try decoder.decode(LivingPullRequest.self, from: Data(json.utf8))
        XCTAssertEqual(pr.mergeStateStatus, .hasHooks)
    }
}
