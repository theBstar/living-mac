// Database: shared GRDB queue + migrations for Living's local SQLite store at
// ~/Library/Application Support/Living/living.sqlite.
//
// Owned tables (Lane A):
//   - projects: registered git repos the user has added
//
// Future tables (later lanes) will hang off the same migrator.

import Foundation
import GRDB

public final class Database {
    public let queue: DatabaseQueue

    public init(url: URL) throws {
        let parent = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: parent,
            withIntermediateDirectories: true
        )
        self.queue = try DatabaseQueue(path: url.path)
        try Database.migrator.migrate(self.queue)
    }

    /// In-memory database for tests.
    public static func inMemory() throws -> Database {
        let db = try Database(_inMemory: ())
        return db
    }

    private init(_inMemory: Void) throws {
        self.queue = try DatabaseQueue()
        try Database.migrator.migrate(self.queue)
    }

    /// Default on-disk location.
    public static func defaultURL(fileManager: FileManager = .default) -> URL {
        let support = fileManager
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return support
            .appendingPathComponent("Living", isDirectory: true)
            .appendingPathComponent("living.sqlite")
    }

    static var migrator: DatabaseMigrator {
        var m = DatabaseMigrator()
        m.registerMigration("v1_projects") { db in
            try db.create(table: "projects") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("path", .text).notNull().unique()
                t.column("default_branch", .text).notNull()
                t.column("created_at", .double).notNull()
                t.column("last_used_at", .double).notNull()
            }
        }
        return m
    }
}
