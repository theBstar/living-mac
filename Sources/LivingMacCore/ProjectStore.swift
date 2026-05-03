// ProjectStore: CRUD for Project records on top of the shared GRDB queue.
// Publishes the current list as `@Published` so the SwiftUI sidebar switcher
// reacts without manual refresh wiring.

import Foundation
import Combine
import GRDB

@MainActor
public final class ProjectStore: ObservableObject {
    @Published public private(set) var projects: [Project] = []

    private let database: Database

    public init(database: Database) {
        self.database = database
    }

    public func reload() async throws {
        let rows: [Project] = try await Task.detached { [database] in
            try database.queue.read { db in
                try Row.fetchAll(db, sql: """
                    SELECT id, name, path, default_branch, created_at, last_used_at
                    FROM projects
                    ORDER BY last_used_at DESC
                """).map(Self.decodeRow)
            }
        }.value
        self.projects = rows
    }

    public func add(_ project: Project) async throws {
        try await Task.detached { [database] in
            try database.queue.write { db in
                try db.execute(sql: """
                    INSERT INTO projects (id, name, path, default_branch, created_at, last_used_at)
                    VALUES (?, ?, ?, ?, ?, ?)
                """, arguments: [
                    project.id,
                    project.name,
                    project.path.path,
                    project.defaultBranch,
                    project.createdAt.timeIntervalSince1970,
                    project.lastUsedAt.timeIntervalSince1970
                ])
            }
        }.value
        try await reload()
    }

    public func update(_ project: Project) async throws {
        try await Task.detached { [database] in
            try database.queue.write { db in
                try db.execute(sql: """
                    UPDATE projects
                    SET name = ?, path = ?, default_branch = ?, last_used_at = ?
                    WHERE id = ?
                """, arguments: [
                    project.name,
                    project.path.path,
                    project.defaultBranch,
                    project.lastUsedAt.timeIntervalSince1970,
                    project.id
                ])
            }
        }.value
        try await reload()
    }

    public func remove(id: String) async throws {
        try await Task.detached { [database] in
            try database.queue.write { db in
                try db.execute(sql: "DELETE FROM projects WHERE id = ?", arguments: [id])
            }
        }.value
        try await reload()
    }

    /// Marks a project as recently-used (for ordering).
    public func touch(id: String) async throws {
        let now = Date().timeIntervalSince1970
        try await Task.detached { [database] in
            try database.queue.write { db in
                try db.execute(sql: """
                    UPDATE projects SET last_used_at = ? WHERE id = ?
                """, arguments: [now, id])
            }
        }.value
        try await reload()
    }

    public func project(id: String) -> Project? {
        projects.first { $0.id == id }
    }

    private static func decodeRow(_ row: Row) -> Project {
        Project(
            id: row["id"],
            name: row["name"],
            path: URL(fileURLWithPath: row["path"]),
            defaultBranch: row["default_branch"],
            createdAt: Date(timeIntervalSince1970: row["created_at"]),
            lastUsedAt: Date(timeIntervalSince1970: row["last_used_at"])
        )
    }
}
