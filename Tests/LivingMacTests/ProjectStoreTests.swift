import XCTest
@testable import LivingMacCore

final class ProjectStoreTests: XCTestCase {
    func testAddReloadList() async throws {
        let db = try Database.inMemory()
        let store = await ProjectStore(database: db)

        let p1 = Project(name: "Repo One", path: URL(fileURLWithPath: "/tmp/repo-one-\(UUID().uuidString)"))
        try await store.add(p1)

        let projects = await store.projects
        XCTAssertEqual(projects.count, 1)
        XCTAssertEqual(projects.first?.name, "Repo One")
        XCTAssertEqual(projects.first?.path.path, p1.path.path)
    }

    func testUpdateRenamesProject() async throws {
        let db = try Database.inMemory()
        let store = await ProjectStore(database: db)

        var p = Project(name: "Old", path: URL(fileURLWithPath: "/tmp/p-\(UUID().uuidString)"))
        try await store.add(p)
        p.name = "New"
        try await store.update(p)

        let after = await store.project(id: p.id)
        XCTAssertEqual(after?.name, "New")
    }

    func testRemoveDeletesProject() async throws {
        let db = try Database.inMemory()
        let store = await ProjectStore(database: db)

        let p = Project(name: "X", path: URL(fileURLWithPath: "/tmp/p-\(UUID().uuidString)"))
        try await store.add(p)
        try await store.remove(id: p.id)

        let projects = await store.projects
        XCTAssertTrue(projects.isEmpty)
    }

    func testListSortsByLastUsedDesc() async throws {
        let db = try Database.inMemory()
        let store = await ProjectStore(database: db)

        let older = Project(
            name: "older",
            path: URL(fileURLWithPath: "/tmp/older-\(UUID().uuidString)"),
            lastUsedAt: Date(timeIntervalSince1970: 100)
        )
        let newer = Project(
            name: "newer",
            path: URL(fileURLWithPath: "/tmp/newer-\(UUID().uuidString)"),
            lastUsedAt: Date(timeIntervalSince1970: 200)
        )

        try await store.add(older)
        try await store.add(newer)

        let projects = await store.projects
        XCTAssertEqual(projects.first?.name, "newer")
        XCTAssertEqual(projects.last?.name, "older")
    }

    func testTouchBumpsLastUsed() async throws {
        let db = try Database.inMemory()
        let store = await ProjectStore(database: db)

        let a = Project(
            name: "A",
            path: URL(fileURLWithPath: "/tmp/a-\(UUID().uuidString)"),
            lastUsedAt: Date(timeIntervalSince1970: 100)
        )
        let b = Project(
            name: "B",
            path: URL(fileURLWithPath: "/tmp/b-\(UUID().uuidString)"),
            lastUsedAt: Date(timeIntervalSince1970: 200)
        )
        try await store.add(a)
        try await store.add(b)
        try await store.touch(id: a.id)

        let projects = await store.projects
        XCTAssertEqual(projects.first?.id, a.id, "touched project should sort first")
    }
}
