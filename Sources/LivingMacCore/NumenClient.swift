// NumenClient: HTTP client for the Numen cloud's /api/living/* endpoints and
// the get_context MCP-shaped REST shim used for context preview before
// dispatch.
//
// Auth: Bearer token retrieved via TokenProvider (Keychain in production,
// in-memory fake in tests).
//
// Networking is abstracted via HTTPSession so URLSession can be swapped for a
// recorded fake in tests.

import Foundation

public protocol HTTPSession: AnyObject {
    func send(_ req: URLRequest) async throws -> (Data, HTTPURLResponse)
}

extension URLSession: HTTPSession {
    public func send(_ req: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, resp) = try await self.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw NumenClientError.transport("not an HTTP response")
        }
        return (data, http)
    }
}

public protocol TokenProvider: AnyObject {
    func getToken() -> String?
}

public enum NumenClientError: Error, Equatable {
    case missingToken
    case unauthorized
    case notFound
    case server(status: Int, body: String)
    case decoding(String)
    case transport(String)
    case offline
}

public struct ContextDoc: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let url: String?
    public let source: String
    public let confidence: Double
    public let tokens: Int
    public let snippet: String?

    public init(id: String, title: String, url: String?, source: String, confidence: Double, tokens: Int, snippet: String?) {
        self.id = id
        self.title = title
        self.url = url
        self.source = source
        self.confidence = confidence
        self.tokens = tokens
        self.snippet = snippet
    }
}

public struct ContextPreview: Codable, Equatable, Sendable {
    public let task: String
    public let docs: [ContextDoc]
    public let totalTokens: Int
    public let estimatedCostUsd: Double?

    public init(task: String, docs: [ContextDoc], totalTokens: Int, estimatedCostUsd: Double?) {
        self.task = task
        self.docs = docs
        self.totalTokens = totalTokens
        self.estimatedCostUsd = estimatedCostUsd
    }
}

public struct CreateTaskRequest: Codable, Sendable {
    public let name: String
    public let description: String
    public let runtime: String
    public let docIds: [String]?

    public init(name: String, description: String, runtime: AgentRuntime, docIds: [String]? = nil) {
        self.name = name
        self.description = description
        self.runtime = runtime.rawValue
        self.docIds = docIds
    }
}

public final class NumenClient {
    public let baseURL: URL
    private let session: HTTPSession
    private let tokenProvider: TokenProvider
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(
        baseURL: URL,
        tokenProvider: TokenProvider,
        session: HTTPSession = URLSession.shared
    ) {
        self.baseURL = baseURL
        self.session = session
        self.tokenProvider = tokenProvider
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec
    }

    // MARK: - Endpoints

    public func listTasks() async throws -> [LivingTask] {
        try await get("/api/living/tasks")
    }

    public func createTask(_ req: CreateTaskRequest) async throws -> LivingTask {
        try await post("/api/living/tasks", body: req)
    }

    public func patchStatus(taskId: String, status: TaskStatus) async throws -> LivingTask {
        struct Body: Codable { let status: String }
        return try await patch("/api/living/tasks/\(taskId)/status", body: Body(status: status.rawValue))
    }

    public func postEvent(taskId: String, event: LivingEvent) async throws {
        let _: EmptyResponse = try await post("/api/living/tasks/\(taskId)/events", body: event)
    }

    /// Fetches all backend-stored events for a task. Returned in chronological
    /// order. Used by the per-task event log tab.
    public func taskEvents(taskId: String) async throws -> [LivingEvent] {
        try await get("/api/living/tasks/\(taskId)/events")
    }


    /// Fetch a context preview before dispatch. Mirrors the MCP `get_context`
    /// shape exposed via REST.
    public func getContextPreview(task: String, maxTokens: Int = 4000) async throws -> ContextPreview {
        struct Body: Codable { let task: String; let max_tokens: Int }
        return try await post("/api/living/context/preview", body: Body(task: task, max_tokens: maxTokens))
    }

    // MARK: - Wiki / Living PRD

    /// Lists the orgs the authenticated user belongs to. Mac app uses the
    /// first one as the active org for wiki/PRD calls.
    public func listOrgs() async throws -> [OrgSummary] {
        let page: OrgListPage = try await get("/api/orgs")
        return page.items
    }

    public func getWikiLanding(orgId: String) async throws -> WikiLanding {
        try await get("/api/orgs/\(orgId)/wiki")
    }

    public func getWikiFeature(orgId: String, slug: String) async throws -> WikiFeatureDetail {
        try await get("/api/orgs/\(orgId)/wiki/features/\(slug)")
    }

    public func getWikiConcept(orgId: String, slug: String) async throws -> WikiConceptDetail {
        try await get("/api/orgs/\(orgId)/wiki/concepts/\(slug)")
    }

    /// Triggers wiki regeneration. Returns immediately with the result.
    public func generateWiki(orgId: String) async throws -> WikiGenerateResult {
        try await postEmpty("/api/orgs/\(orgId)/wiki/generate")
    }

    // MARK: - Ship / merge tracking

    public func recordBranchPushed(taskId: String, branchName: String, commitSha: String) async throws {
        struct Body: Codable {
            let branch_name: String
            let commit_sha: String
        }
        let _: EmptyResponse = try await post(
            "/api/living/tasks/\(taskId)/branch-pushed",
            body: Body(branch_name: branchName, commit_sha: commitSha)
        )
    }

    public func upsertPullRequest(
        taskId: String,
        branchName: String,
        baseBranch: String,
        provider: LivingPrProvider,
        prNumber: Int?,
        prUrl: String?,
        commitHeadSha: String?,
        draft: Bool
    ) async throws -> LivingPullRequest {
        struct Body: Codable {
            let branch_name: String
            let base_branch: String
            let provider: String
            let pr_number: Int?
            let pr_url: String?
            let commit_head_sha: String?
            let draft: Bool
        }
        return try await post(
            "/api/living/tasks/\(taskId)/pull-request",
            body: Body(
                branch_name: branchName,
                base_branch: baseBranch,
                provider: provider.rawValue,
                pr_number: prNumber,
                pr_url: prUrl,
                commit_head_sha: commitHeadSha,
                draft: draft
            )
        )
    }

    public func updatePullRequest(
        taskId: String,
        prState: LivingPrState? = nil,
        mergeStateStatus: LivingMergeStateStatus? = nil,
        commitHeadSha: String? = nil
    ) async throws -> LivingPullRequest {
        struct Body: Codable {
            let pr_state: String?
            let merge_state_status: String?
            let commit_head_sha: String?
        }
        return try await patch(
            "/api/living/tasks/\(taskId)/pull-request",
            body: Body(
                pr_state: prState?.rawValue,
                merge_state_status: mergeStateStatus?.rawValue,
                commit_head_sha: commitHeadSha
            )
        )
    }

    public func recordMerge(
        taskId: String,
        strategy: LivingMergeStrategy,
        mergedCommitSha: String
    ) async throws -> LivingPullRequest {
        struct Body: Codable {
            let merge_strategy: String
            let merged_commit_sha: String
        }
        return try await post(
            "/api/living/tasks/\(taskId)/merge",
            body: Body(
                merge_strategy: strategy.rawValue,
                merged_commit_sha: mergedCommitSha
            )
        )
    }

    // MARK: - HTTP helpers

    private struct EmptyResponse: Codable {}

    private func makeRequest(_ method: String, _ path: String) throws -> URLRequest {
        guard let token = tokenProvider.getToken() else {
            throw NumenClientError.missingToken
        }
        var url = baseURL
        url.append(path: path)
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        return req
    }

    private func get<R: Decodable>(_ path: String) async throws -> R {
        let req = try makeRequest("GET", path)
        return try await execute(req)
    }

    private func post<B: Encodable, R: Decodable>(_ path: String, body: B) async throws -> R {
        var req = try makeRequest("POST", path)
        req.httpBody = try encoder.encode(body)
        return try await execute(req)
    }

    private func postEmpty<R: Decodable>(_ path: String) async throws -> R {
        let req = try makeRequest("POST", path)
        return try await execute(req)
    }

    private func patch<B: Encodable, R: Decodable>(_ path: String, body: B) async throws -> R {
        var req = try makeRequest("PATCH", path)
        req.httpBody = try encoder.encode(body)
        return try await execute(req)
    }

    private func execute<R: Decodable>(_ req: URLRequest) async throws -> R {
        let (data, resp): (Data, HTTPURLResponse)
        do {
            (data, resp) = try await session.send(req)
        } catch {
            let nsErr = error as NSError
            if nsErr.domain == NSURLErrorDomain {
                throw NumenClientError.offline
            }
            throw NumenClientError.transport(error.localizedDescription)
        }

        switch resp.statusCode {
        case 200..<300:
            if R.self == EmptyResponse.self {
                return EmptyResponse() as! R
            }
            do {
                return try decoder.decode(R.self, from: data)
            } catch {
                throw NumenClientError.decoding(error.localizedDescription)
            }
        case 401, 403:
            throw NumenClientError.unauthorized
        case 404:
            throw NumenClientError.notFound
        default:
            let body = String(data: data, encoding: .utf8) ?? ""
            throw NumenClientError.server(status: resp.statusCode, body: body)
        }
    }
}

// MARK: - Test scaffolding

public final class FakeHTTPSession: HTTPSession, @unchecked Sendable {
    public struct Recorded {
        public let method: String
        public let url: URL
        public let body: Data?
    }

    public var recorded: [Recorded] = []

    public typealias Responder = (URLRequest) throws -> (Data, HTTPURLResponse)
    public var responder: Responder

    public init(responder: @escaping Responder) {
        self.responder = responder
    }

    public func send(_ req: URLRequest) async throws -> (Data, HTTPURLResponse) {
        recorded.append(Recorded(method: req.httpMethod ?? "", url: req.url!, body: req.httpBody))
        return try responder(req)
    }

    /// Convenience: builds a JSON 200 response from a Codable.
    public static func ok<T: Encodable>(_ value: T) -> (Data, HTTPURLResponse) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let data = (try? enc.encode(value)) ?? Data()
        let url = URL(string: "https://example.invalid")!
        let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        return (data, resp)
    }

    public static func status(_ code: Int, body: String = "") -> (Data, HTTPURLResponse) {
        let url = URL(string: "https://example.invalid")!
        let resp = HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), resp)
    }
}

public final class StaticTokenProvider: TokenProvider {
    public var token: String?
    public init(_ token: String?) { self.token = token }
    public func getToken() -> String? { token }
}
