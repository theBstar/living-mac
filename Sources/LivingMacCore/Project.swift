// Project: a git repository the user has registered with Living. Tasks are
// dispatched into per-project worktrees. Persistence lives in the GRDB-backed
// `ProjectStore` (see Database.swift + ProjectStore.swift).

import Foundation

public struct Project: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let id: String           // uuid
    public var name: String         // user label, defaults to dir name
    public let path: URL            // absolute path to git repo on disk
    public var defaultBranch: String  // detected from origin/HEAD; "main" fallback
    public let createdAt: Date
    public var lastUsedAt: Date

    public init(
        id: String = UUID().uuidString,
        name: String,
        path: URL,
        defaultBranch: String = "main",
        createdAt: Date = Date(),
        lastUsedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.path = path
        self.defaultBranch = defaultBranch
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt
    }
}
