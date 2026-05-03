// Shared model types used across LivingMacCore.
//
// Conceptually mirrored from Emdash's workspace + pty + task abstractions,
// reimplemented natively in Swift.

import Foundation

public enum AgentRuntime: String, Codable, CaseIterable, Sendable {
    case claudeCode = "claude-code"
    case codex = "codex"
    case cursor = "cursor"

    public var displayName: String {
        switch self {
        case .claudeCode: return "Claude Code"
        case .codex: return "Codex"
        case .cursor: return "Cursor"
        }
    }

    /// Best-effort guess at the on-PATH binary name for this runtime.
    public var binaryName: String { rawValue }
}

public enum WorktreeState: String, Codable, Sendable {
    case provisioning
    case ready
    case running
    case draining
    case archived
}

public enum TaskStatus: String, Codable, Sendable {
    case queued
    case spawning
    case running
    case done
    case failed
    case cancelled
}

public struct LivingTask: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public var name: String
    public var description: String
    public var runtime: AgentRuntime
    public var status: TaskStatus
    public var orgId: String
    public var slug: String
    public var createdAt: Date
    public var updatedAt: Date
    public var fetchCount: Int
    public var elapsedSeconds: Int

    public init(
        id: String,
        name: String,
        description: String,
        runtime: AgentRuntime,
        status: TaskStatus = .queued,
        orgId: String,
        slug: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        fetchCount: Int = 0,
        elapsedSeconds: Int = 0
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.runtime = runtime
        self.status = status
        self.orgId = orgId
        self.slug = slug
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.fetchCount = fetchCount
        self.elapsedSeconds = elapsedSeconds
    }
}

public struct Worktree: Codable, Identifiable, Equatable, Sendable {
    public let id: String        // matches taskId for v0
    public let taskId: String
    public let projectId: String  // host project; "" for legacy decoded rows
    public let orgId: String
    public let slug: String
    public let path: String      // absolute path on disk
    public let repoRoot: String  // absolute path to the host git repo
    public let branch: String    // e.g. "living/<slug>-<taskShort>"
    public var state: WorktreeState
    public var pid: Int32?
    public var createdAt: Date
    public var archivedAt: Date?

    public init(
        id: String,
        taskId: String,
        projectId: String = "",
        orgId: String,
        slug: String,
        path: String,
        repoRoot: String = "",
        branch: String,
        state: WorktreeState = .provisioning,
        pid: Int32? = nil,
        createdAt: Date = Date(),
        archivedAt: Date? = nil
    ) {
        self.id = id
        self.taskId = taskId
        self.projectId = projectId
        self.orgId = orgId
        self.slug = slug
        self.path = path
        self.repoRoot = repoRoot
        self.branch = branch
        self.state = state
        self.pid = pid
        self.createdAt = createdAt
        self.archivedAt = archivedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, taskId, projectId, orgId, slug, path, repoRoot, branch
        case state, pid, createdAt, archivedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.taskId = try c.decode(String.self, forKey: .taskId)
        self.projectId = try c.decodeIfPresent(String.self, forKey: .projectId) ?? ""
        self.orgId = try c.decode(String.self, forKey: .orgId)
        self.slug = try c.decode(String.self, forKey: .slug)
        self.path = try c.decode(String.self, forKey: .path)
        self.repoRoot = try c.decodeIfPresent(String.self, forKey: .repoRoot) ?? ""
        self.branch = try c.decode(String.self, forKey: .branch)
        self.state = try c.decode(WorktreeState.self, forKey: .state)
        self.pid = try c.decodeIfPresent(Int32.self, forKey: .pid)
        self.createdAt = try c.decode(Date.self, forKey: .createdAt)
        self.archivedAt = try c.decodeIfPresent(Date.self, forKey: .archivedAt)
    }
}

public enum TerminalLineKind: String, Codable, Sendable {
    case stdout
    case stderr
    case info
    case ok
    case error
    case mcp
    case system
}

public struct TerminalLine: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let kind: TerminalLineKind
    public let text: String
    public let timestamp: Date

    public init(id: UUID = UUID(), kind: TerminalLineKind, text: String, timestamp: Date = Date()) {
        self.id = id
        self.kind = kind
        self.text = text
        self.timestamp = timestamp
    }
}

/// A lifecycle event the Mac app POSTs to /api/living/tasks/{id}/events.
public struct LivingEvent: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case worktreeSpawn = "worktree_spawn"
        case worktreeArchive = "worktree_archive"
        case sessionStart = "session_start"
        case sessionComplete = "session_complete"
        case agentIntervention = "agent_intervention"
        case statusTransition = "status_transition"
    }

    public let id: UUID
    public let taskId: String
    public let kind: Kind
    public let payload: [String: AnyCodable]
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        taskId: String,
        kind: Kind,
        payload: [String: AnyCodable] = [:],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.taskId = taskId
        self.kind = kind
        self.payload = payload
        self.createdAt = createdAt
    }
}

/// Tiny type-erased Codable used for event payloads where the schema varies
/// per kind. Avoids pulling in a JSON-any dependency.
public struct AnyCodable: Codable, Equatable, Sendable {
    public let value: Sendable

    public init(_ value: Sendable) {
        self.value = value
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self.value = NSNull()
        } else if let b = try? c.decode(Bool.self) {
            self.value = b
        } else if let i = try? c.decode(Int.self) {
            self.value = i
        } else if let d = try? c.decode(Double.self) {
            self.value = d
        } else if let s = try? c.decode(String.self) {
            self.value = s
        } else if let a = try? c.decode([AnyCodable].self) {
            self.value = a
        } else if let o = try? c.decode([String: AnyCodable].self) {
            self.value = o
        } else {
            throw DecodingError.dataCorruptedError(
                in: c, debugDescription: "Unsupported AnyCodable value"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch value {
        case is NSNull:
            try c.encodeNil()
        case let b as Bool:
            try c.encode(b)
        case let i as Int:
            try c.encode(i)
        case let d as Double:
            try c.encode(d)
        case let s as String:
            try c.encode(s)
        case let a as [AnyCodable]:
            try c.encode(a)
        case let o as [String: AnyCodable]:
            try c.encode(o)
        default:
            throw EncodingError.invalidValue(value, .init(
                codingPath: encoder.codingPath,
                debugDescription: "Unsupported AnyCodable value"
            ))
        }
    }

    public static func == (lhs: AnyCodable, rhs: AnyCodable) -> Bool {
        switch (lhs.value, rhs.value) {
        case (is NSNull, is NSNull): return true
        case let (l as Bool, r as Bool): return l == r
        case let (l as Int, r as Int): return l == r
        case let (l as Double, r as Double): return l == r
        case let (l as String, r as String): return l == r
        case let (l as [AnyCodable], r as [AnyCodable]): return l == r
        case let (l as [String: AnyCodable], r as [String: AnyCodable]): return l == r
        default: return false
        }
    }
}

/// Slugifies a free-form task name into a filesystem-safe slug.
public func slugify(_ s: String, max: Int = 40) -> String {
    let lower = s.lowercased()
    var out = ""
    var lastDash = false
    for ch in lower {
        if ch.isLetter || ch.isNumber {
            out.append(ch)
            lastDash = false
        } else if !lastDash && !out.isEmpty {
            out.append("-")
            lastDash = true
        }
    }
    while out.hasSuffix("-") { out.removeLast() }
    if out.count > max {
        out = String(out.prefix(max))
        while out.hasSuffix("-") { out.removeLast() }
    }
    return out.isEmpty ? "task" : out
}

// ── Ship / merge tracking ────────────────────────────────────────────

public enum LivingPrProvider: String, Codable, Sendable {
    case github
    case local
}

public enum LivingPrState: String, Codable, Sendable {
    case none
    case draft
    case open
    case merged
    case closed
}

public enum LivingMergeStateStatus: String, Codable, Sendable {
    case unknown
    case clean
    case dirty
    case behind
    case blocked
    case hasHooks = "has_hooks"
}

public enum LivingMergeStrategy: String, Codable, Sendable {
    case merge
    case squash
    case rebase
}

/// Mirror of the backend living_pull_requests row. The Mac app gets one of
/// these back from each `/api/living/tasks/{id}/pull-request` and `/merge`
/// call; the AppStore caches it on the corresponding LivingTask.
public struct LivingPullRequest: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let taskId: String
    public let orgId: String
    public let branchName: String
    public let baseBranch: String
    public let commitHeadSha: String?
    public let provider: LivingPrProvider
    public let prNumber: Int?
    public let prUrl: String?
    public let prState: LivingPrState
    public let mergeStateStatus: LivingMergeStateStatus
    public let mergeStrategy: LivingMergeStrategy?
    public let createdAt: Date
    public let updatedAt: Date
    public let mergedAt: Date?

    public init(
        id: String,
        taskId: String,
        orgId: String,
        branchName: String,
        baseBranch: String,
        commitHeadSha: String?,
        provider: LivingPrProvider,
        prNumber: Int?,
        prUrl: String?,
        prState: LivingPrState,
        mergeStateStatus: LivingMergeStateStatus,
        mergeStrategy: LivingMergeStrategy?,
        createdAt: Date,
        updatedAt: Date,
        mergedAt: Date?
    ) {
        self.id = id
        self.taskId = taskId
        self.orgId = orgId
        self.branchName = branchName
        self.baseBranch = baseBranch
        self.commitHeadSha = commitHeadSha
        self.provider = provider
        self.prNumber = prNumber
        self.prUrl = prUrl
        self.prState = prState
        self.mergeStateStatus = mergeStateStatus
        self.mergeStrategy = mergeStrategy
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.mergedAt = mergedAt
    }

    enum CodingKeys: String, CodingKey {
        case id
        case taskId = "task_id"
        case orgId = "org_id"
        case branchName = "branch_name"
        case baseBranch = "base_branch"
        case commitHeadSha = "commit_head_sha"
        case provider
        case prNumber = "pr_number"
        case prUrl = "pr_url"
        case prState = "pr_state"
        case mergeStateStatus = "merge_state_status"
        case mergeStrategy = "merge_strategy"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case mergedAt = "merged_at"
    }
}
