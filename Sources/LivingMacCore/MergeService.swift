// MergeService: ship-tab backend. Wraps `gh` and `git` shell calls into
// async methods the SwiftUI view can consume. Every method is testable via
// `CommandRunning` injection (FakeCommandRunner in tests).
//
// Two merge modes:
//
//   PR mode  — push branch, open PR via gh, poll its merge state, then
//              `gh pr merge --squash|--merge|--rebase`. Mirrors emdash's
//              Octokit-based merge but uses the user's local gh CLI auth.
//   Local mode — straight git merge into the base branch on the host repo.
//                No PR, no review gate. For users who skip GitHub entirely.
//
// Per-repo serialization is enforced by GitOpQueue: parallel ship operations
// against the same repoRoot run one at a time so `git switch + merge + commit`
// stays atomic.

import Foundation

public enum MergeMode: String, Sendable {
    case pullRequest
    case local
}

public enum GhAuthState: Equatable, Sendable {
    case authenticated(host: String, user: String)
    case needsLogin
}

public struct PullRequestRef: Equatable, Sendable {
    public let number: Int
    public let url: String
    public let headSha: String

    public init(number: Int, url: String, headSha: String) {
        self.number = number
        self.url = url
        self.headSha = headSha
    }
}

public struct PullRequestState: Codable, Equatable, Sendable {
    public let state: String              // OPEN, MERGED, CLOSED
    public let mergeStateStatus: String   // CLEAN, DIRTY, BEHIND, ...
    public let mergeable: String?         // MERGEABLE, CONFLICTING, UNKNOWN
    public let headRefOid: String

    public init(state: String, mergeStateStatus: String, mergeable: String?, headRefOid: String) {
        self.state = state
        self.mergeStateStatus = mergeStateStatus
        self.mergeable = mergeable
        self.headRefOid = headRefOid
    }
}

public enum MergeServiceError: Error, Equatable {
    case ghNotInstalled
    case ghNotAuthenticated
    case unknownRemote(String)
    case prCreateFailed(String)
    case prMergeFailed(String)
    case localMergeFailed(String)
    case pushFailed(String)
    case dirtyBaseBranch(String)
    case rebaseConflict(String)
}

public final class MergeService {
    private let commands: CommandRunning
    private let queue: GitOpQueue

    public init(commands: CommandRunning = SystemCommandRunner(), queue: GitOpQueue = GitOpQueue()) {
        self.commands = commands
        self.queue = queue
    }

    // MARK: - gh auth

    public func checkGhAuth() async -> GhAuthState {
        let result: CommandResult
        do {
            result = try commands.run("gh", args: ["auth", "status"], cwd: nil)
        } catch let err as CommandError {
            // gh exits non-zero with the human-readable error on stderr when
            // not authed. Treat that path as needsLogin rather than throwing
            // (the UI uses this to render the "Run gh auth login" banner).
            if err.exitCode == 127 {
                return .needsLogin
            }
            return Self.parseAuthStatus(stderr: err.stderr, stdout: err.stdout) ?? .needsLogin
        } catch {
            return .needsLogin
        }
        return Self.parseAuthStatus(stderr: result.stderr, stdout: result.stdout) ?? .needsLogin
    }

    /// Parses `gh auth status` output. gh prints to stderr historically and
    /// to stdout in newer versions; we look at both. Looks for lines like:
    ///   "✓ Logged in to github.com account theBstar (keyring)"
    /// If neither stream contains a "logged in" line, returns nil so the
    /// caller renders needsLogin.
    static func parseAuthStatus(stderr: String, stdout: String) -> GhAuthState? {
        let combined = stderr + "\n" + stdout
        for raw in combined.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            // Match "Logged in to <host> as <user>" (older gh) and
            // "Logged in to <host> account <user>" (newer gh).
            if let host = extract(after: "Logged in to ", before: " ", in: line) {
                if let user = extract(after: " as ", before: " ", in: line)
                    ?? extract(after: " account ", before: " ", in: line) {
                    return .authenticated(host: host, user: user)
                }
                // gh sometimes ends the host token at end-of-line if no
                // trailing whitespace.
                return .authenticated(host: host, user: "")
            }
        }
        return nil
    }

    private static func extract(after prefix: String, before suffix: String, in line: String) -> String? {
        guard let pStart = line.range(of: prefix) else { return nil }
        let after = line[pStart.upperBound...]
        guard let sStart = after.range(of: suffix) else { return nil }
        return String(after[..<sStart.lowerBound])
    }

    // MARK: - Push + PR create

    public func pushBranch(worktree: Worktree) async throws -> String {
        try await queue.run(repo: worktree.repoRoot) { [commands, weak self] in
            guard let self = self else { return "" }
            do {
                _ = try commands.run("git", args: ["push", "-u", "origin", worktree.branch], cwd: worktree.path)
            } catch let err as CommandError {
                throw MergeServiceError.pushFailed(err.stderr.isEmpty ? err.stdout : err.stderr)
            }
            return try self.headSha(worktreePath: worktree.path)
        }
    }

    /// Resolves the worktree's HEAD commit sha (`git rev-parse HEAD`).
    public func headSha(worktreePath: String) throws -> String {
        let r = try commands.run("git", args: ["rev-parse", "HEAD"], cwd: worktreePath)
        return r.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Inspects `origin` and returns owner/repo. Supports ssh + https URLs.
    public func repoSlug(worktree: Worktree) throws -> String {
        let r = try commands.run("git", args: ["remote", "get-url", "origin"], cwd: worktree.path)
        let raw = r.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = Self.parseRemoteURL(raw) else {
            throw MergeServiceError.unknownRemote(raw)
        }
        return "\(parsed.owner)/\(parsed.repo)"
    }

    /// Public for tests. Handles:
    ///   git@github.com:owner/repo.git          (ssh)
    ///   ssh://git@github.com/owner/repo.git    (ssh-url)
    ///   https://github.com/owner/repo[.git]    (https)
    public static func parseRemoteURL(_ url: String) -> (owner: String, repo: String)? {
        var s = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasSuffix(".git") { s = String(s.dropLast(4)) }
        // ssh shorthand: git@host:owner/repo
        if let colon = s.firstIndex(of: ":"), s.contains("@"), !s.contains("://") {
            let path = String(s[s.index(after: colon)...])
            return splitOwnerRepo(path)
        }
        // url form: scheme://host/owner/repo
        if let url = URL(string: s) {
            let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return splitOwnerRepo(path)
        }
        return nil
    }

    private static func splitOwnerRepo(_ path: String) -> (owner: String, repo: String)? {
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return nil }
        return (parts[parts.count - 2], parts[parts.count - 1])
    }

    /// Determines the default branch for `origin` via
    /// `git symbolic-ref refs/remotes/origin/HEAD`. Falls back to `main`.
    public func defaultBaseBranch(worktree: Worktree) -> String {
        if let r = try? commands.run("git", args: ["symbolic-ref", "refs/remotes/origin/HEAD"], cwd: worktree.path) {
            let line = r.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            if let last = line.split(separator: "/").last {
                return String(last)
            }
        }
        return "main"
    }

    public func createPullRequest(
        worktree: Worktree,
        baseBranch: String,
        title: String,
        body: String,
        draft: Bool
    ) async throws -> PullRequestRef {
        let slug = try repoSlug(worktree: worktree)
        var args: [String] = [
            "pr", "create",
            "--repo", slug,
            "--base", baseBranch,
            "--head", worktree.branch,
            "--title", title,
            "--body-file", "-",
        ]
        if draft { args.append("--draft") }
        let result: CommandResult
        do {
            result = try commands.run("gh", args: args, cwd: worktree.path, stdin: body)
        } catch let err as CommandError {
            throw MergeServiceError.prCreateFailed(err.stderr.isEmpty ? err.stdout : err.stderr)
        }
        // gh prints the PR URL as the last non-empty line.
        let url = result.stdout
            .split(separator: "\n")
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .last(where: { !$0.isEmpty }) ?? ""
        guard let number = Self.parsePrNumber(from: url) else {
            throw MergeServiceError.prCreateFailed("could not parse PR number from gh output: \(result.stdout)")
        }
        let head = try headSha(worktreePath: worktree.path)
        return PullRequestRef(number: number, url: url, headSha: head)
    }

    /// Pulls the trailing `/<number>` off a `gh pr create` URL.
    public static func parsePrNumber(from url: String) -> Int? {
        guard let last = url.split(separator: "/").last else { return nil }
        return Int(last)
    }

    public func fetchPullRequestState(repoSlug: String, prNumber: Int) async throws -> PullRequestState {
        let r = try commands.run(
            "gh",
            args: [
                "pr", "view", "\(prNumber)",
                "--repo", repoSlug,
                "--json", "state,mergeStateStatus,mergeable,headRefOid",
            ],
            cwd: nil
        )
        let data = Data(r.stdout.utf8)
        let dec = JSONDecoder()
        struct Raw: Codable {
            let state: String
            let mergeStateStatus: String
            let mergeable: String?
            let headRefOid: String
        }
        let raw = try dec.decode(Raw.self, from: data)
        return PullRequestState(
            state: raw.state,
            mergeStateStatus: raw.mergeStateStatus,
            mergeable: raw.mergeable,
            headRefOid: raw.headRefOid
        )
    }

    public func mergePullRequest(repoSlug: String, prNumber: Int, strategy: LivingMergeStrategy) async throws {
        let flag: String = {
            switch strategy {
            case .merge: return "--merge"
            case .squash: return "--squash"
            case .rebase: return "--rebase"
            }
        }()
        do {
            _ = try commands.run(
                "gh",
                args: ["pr", "merge", "\(prNumber)", "--repo", repoSlug, flag],
                cwd: nil
            )
        } catch let err as CommandError {
            throw MergeServiceError.prMergeFailed(err.stderr.isEmpty ? err.stdout : err.stderr)
        }
    }

    // MARK: - Local merge

    /// Runs entirely on the host repo (worktree.repoRoot), not the worktree
    /// path. Returns the new HEAD sha of the base branch after the merge.
    public func localMerge(
        worktree: Worktree,
        baseBranch: String,
        strategy: LivingMergeStrategy,
        commitMessage: String
    ) async throws -> String {
        try await queue.run(repo: worktree.repoRoot) { [commands, weak self] in
            guard let self = self else { return "" }
            // 1. Pre-flight: clean working tree on the host repo.
            let status = try commands.run("git", args: ["status", "--porcelain"], cwd: worktree.repoRoot)
            if !status.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw MergeServiceError.dirtyBaseBranch(
                    "host repo at \(worktree.repoRoot) has uncommitted changes — commit or stash first"
                )
            }

            // 2. Refresh and switch.
            do {
                _ = try commands.run("git", args: ["fetch", "origin"], cwd: worktree.repoRoot)
                _ = try commands.run("git", args: ["switch", baseBranch], cwd: worktree.repoRoot)
                _ = try commands.run("git", args: ["pull", "--ff-only"], cwd: worktree.repoRoot)
            } catch let err as CommandError {
                throw MergeServiceError.localMergeFailed(err.stderr.isEmpty ? err.stdout : err.stderr)
            }

            // 3. Strategy-specific merge.
            do {
                switch strategy {
                case .squash:
                    _ = try commands.run("git", args: ["merge", "--squash", worktree.branch], cwd: worktree.repoRoot)
                    _ = try commands.run("git", args: ["commit", "-m", commitMessage], cwd: worktree.repoRoot)
                case .merge:
                    _ = try commands.run("git", args: ["merge", "--no-ff", worktree.branch, "-m", commitMessage], cwd: worktree.repoRoot)
                case .rebase:
                    do {
                        _ = try commands.run("git", args: ["rebase", baseBranch], cwd: worktree.path)
                    } catch let err as CommandError {
                        // Abort the in-progress rebase so the worktree is left clean.
                        _ = try? commands.run("git", args: ["rebase", "--abort"], cwd: worktree.path)
                        throw MergeServiceError.rebaseConflict(err.stderr.isEmpty ? err.stdout : err.stderr)
                    }
                    _ = try commands.run("git", args: ["merge", "--ff-only", worktree.branch], cwd: worktree.repoRoot)
                }
            } catch let err as CommandError {
                throw MergeServiceError.localMergeFailed(err.stderr.isEmpty ? err.stdout : err.stderr)
            }

            return try self.headSha(worktreePath: worktree.repoRoot)
        }
    }
}
