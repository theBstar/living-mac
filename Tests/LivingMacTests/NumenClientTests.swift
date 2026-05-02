import XCTest
@testable import LivingMacCore

final class NumenClientTests: XCTestCase {
    let baseURL = URL(string: "https://numen.team")!

    func makeClient(token: String? = "test-token", responder: @escaping FakeHTTPSession.Responder) -> (NumenClient, FakeHTTPSession) {
        let session = FakeHTTPSession(responder: responder)
        let client = NumenClient(baseURL: baseURL, tokenProvider: StaticTokenProvider(token), session: session)
        return (client, session)
    }

    func testListTasksHappyPath() async throws {
        let task = LivingTask(id: "t1", name: "n", description: "d", runtime: .claudeCode, orgId: "o", slug: "s")
        let (client, session) = makeClient { _ in
            FakeHTTPSession.ok([task])
        }
        let result = try await client.listTasks()
        XCTAssertEqual(result.first?.id, "t1")
        XCTAssertEqual(session.recorded.first?.method, "GET")
        XCTAssertTrue(session.recorded.first!.url.path.contains("/api/living/tasks"))
    }

    func testCreateTaskHappyPath() async throws {
        let task = LivingTask(id: "t1", name: "n", description: "d", runtime: .claudeCode, orgId: "o", slug: "s")
        let (client, session) = makeClient { _ in FakeHTTPSession.ok(task) }
        let req = CreateTaskRequest(name: "n", description: "d", runtime: .claudeCode)
        let result = try await client.createTask(req)
        XCTAssertEqual(result.id, "t1")
        XCTAssertEqual(session.recorded.first?.method, "POST")
    }

    func testPatchStatusHappyPath() async throws {
        let task = LivingTask(id: "t1", name: "n", description: "d", runtime: .claudeCode, status: .done, orgId: "o", slug: "s")
        let (client, session) = makeClient { _ in FakeHTTPSession.ok(task) }
        let result = try await client.patchStatus(taskId: "t1", status: .done)
        XCTAssertEqual(result.status, .done)
        XCTAssertEqual(session.recorded.first?.method, "PATCH")
    }

    func testPostEventHappyPath() async throws {
        let (client, session) = makeClient { _ in
            (Data("{}".utf8), HTTPURLResponse(url: URL(string: "https://x")!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        try await client.postEvent(taskId: "t1", event: LivingEvent(taskId: "t1", kind: .sessionStart))
        XCTAssertEqual(session.recorded.first?.method, "POST")
    }

    func testGetContextPreviewHappyPath() async throws {
        let preview = ContextPreview(
            task: "build login",
            docs: [ContextDoc(id: "d1", title: "PRD", url: nil, source: "notion", confidence: 0.9, tokens: 1200, snippet: nil)],
            totalTokens: 1200,
            estimatedCostUsd: 0.0024
        )
        let (client, _) = makeClient { _ in FakeHTTPSession.ok(preview) }
        let result = try await client.getContextPreview(task: "build login")
        XCTAssertEqual(result.docs.count, 1)
        XCTAssertEqual(result.docs.first?.id, "d1")
    }

    func testMissingTokenThrows() async {
        let (client, _) = makeClient(token: nil) { _ in FakeHTTPSession.ok([] as [LivingTask]) }
        do {
            _ = try await client.listTasks()
            XCTFail("expected throw")
        } catch NumenClientError.missingToken {
            // expected
        } catch {
            XCTFail("wrong error: \(error)")
        }
    }

    func testUnauthorizedMaps401() async {
        let (client, _) = makeClient { _ in FakeHTTPSession.status(401, body: "nope") }
        do {
            _ = try await client.listTasks()
            XCTFail("expected throw")
        } catch NumenClientError.unauthorized {
            // expected
        } catch {
            XCTFail("wrong error: \(error)")
        }
    }

    func testNotFoundMaps404() async {
        let (client, _) = makeClient { _ in FakeHTTPSession.status(404) }
        do {
            _ = try await client.patchStatus(taskId: "t1", status: .done)
            XCTFail("expected throw")
        } catch NumenClientError.notFound {
            // expected
        } catch {
            XCTFail("wrong error: \(error)")
        }
    }

    func testServerErrorMaps5xx() async {
        let (client, _) = makeClient { _ in FakeHTTPSession.status(500, body: "boom") }
        do {
            _ = try await client.listTasks()
            XCTFail("expected throw")
        } catch let NumenClientError.server(status, body) {
            XCTAssertEqual(status, 500)
            XCTAssertEqual(body, "boom")
        } catch {
            XCTFail("wrong error: \(error)")
        }
    }

    func testTransportErrorMapsToOffline() async {
        let nsErr = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
        let (client, _) = makeClient { _ in throw nsErr }
        do {
            _ = try await client.listTasks()
            XCTFail("expected throw")
        } catch NumenClientError.offline {
            // expected
        } catch {
            XCTFail("wrong error: \(error)")
        }
    }

    func testAuthorizationHeaderPresent() async throws {
        let task = LivingTask(id: "t1", name: "n", description: "d", runtime: .claudeCode, orgId: "o", slug: "s")
        var captured: URLRequest?
        let session = FakeHTTPSession { req in
            captured = req
            return FakeHTTPSession.ok([task])
        }
        let client = NumenClient(baseURL: baseURL, tokenProvider: StaticTokenProvider("hunter2"), session: session)
        _ = try await client.listTasks()
        XCTAssertEqual(captured?.value(forHTTPHeaderField: "Authorization"), "Bearer hunter2")
    }
}
