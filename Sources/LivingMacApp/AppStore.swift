// AppStore: thin observable view-model that wires LivingMacCore modules into
// the SwiftUI tree. Spike scope — most state is in-memory; cloud sync is best-
// effort.

import Foundation
import Combine
import SwiftUI
import LivingMacCore

@MainActor
final class AppStore: ObservableObject {
    @Published var tasks: [LivingTask] = []
    @Published var selectedTaskId: String?
    @Published var rightPaneCollapsed: Bool = false
    @Published var rightPaneTab: RightPaneTab = .terminal
    @Published var newTaskState: NewTaskState = .closed
    @Published var lines: [String: [TerminalLine]] = [:]
    @Published var filter: String = ""
    @Published var focusFilterRequest: UUID = UUID()
    @Published var loginPrompt: Bool = false
    @Published private(set) var apiBase: String

    static let apiBaseUserDefaultsKey = "livingApiBase"
    static let apiBaseDefault = "https://numen.team"
    static let apiBaseLocalhost = "http://localhost:8001"

    /// Resolution order, most-specific first:
    /// 1. UserDefaults (set via Settings UI, persists across launches)
    /// 2. ``LIVING_API_BASE`` env var (legacy ``swift run`` path; not
    ///    inherited by .app bundles launched via ``open``)
    /// 3. Production default
    static func resolveInitialApiBase() -> String {
        if let stored = UserDefaults.standard.string(forKey: apiBaseUserDefaultsKey),
           !stored.isEmpty {
            return stored
        }
        if let env = ProcessInfo.processInfo.environment["LIVING_API_BASE"],
           !env.isEmpty {
            return env
        }
        return apiBaseDefault
    }

    enum RightPaneTab: String, CaseIterable, Identifiable {
        case terminal, context, files, diff
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
    }

    enum NewTaskState: Equatable {
        case closed
        case composing(text: String, runtime: AgentRuntime)
        case previewing(preview: ContextPreview, runtime: AgentRuntime, included: Set<String>)
        case dispatching
    }

    private let keychain: KeychainAuth
    private var numen: NumenClient
    private var queue: EventQueue
    private let livingDir: URL
    private let worktreeManager: WorktreeManager
    private var subprocesses: [String: AgentSubprocess] = [:]
    private var subscriptions: [String: AnyCancellable] = [:]

    init() {
        let backend: KeychainBackend
        #if canImport(Security)
        backend = SecKeychainBackend()
        #else
        backend = InMemoryKeychainBackend()
        #endif
        self.keychain = KeychainAuth(backend: backend)

        let initial = AppStore.resolveInitialApiBase()
        self.apiBase = initial
        self.numen = NumenClient(
            baseURL: URL(string: initial) ?? URL(string: AppStore.apiBaseDefault)!,
            tokenProvider: keychain
        )
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let livingDir = support.appendingPathComponent("Living", isDirectory: true)
        try? FileManager.default.createDirectory(at: livingDir, withIntermediateDirectories: true)
        self.livingDir = livingDir
        self.queue = EventQueue(storeURL: livingDir.appendingPathComponent("events.jsonl"), sink: numen)

        let home = FileManager.default.homeDirectoryForCurrentUser
        self.worktreeManager = WorktreeManager(
            config: WorktreeManagerConfig(
                rootDir: home.appendingPathComponent("wt"),
                repoRoot: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            )
        )

        try? worktreeManager.reconcile()

        if keychain.getToken() == nil {
            loginPrompt = true
        }
    }

    /// Switch the API target. Persists to UserDefaults, rebuilds NumenClient
    /// and EventQueue (the queue's on-disk JSONL state survives), and refreshes
    /// task list against the new endpoint. Already-running agent subprocesses
    /// keep their original MCP URL — they were spawned with it baked into env,
    /// and yanking the rug mid-run is worse than letting them finish on the
    /// old endpoint.
    func setApiBase(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              url.host != nil else {
            return
        }
        UserDefaults.standard.set(trimmed, forKey: AppStore.apiBaseUserDefaultsKey)
        apiBase = trimmed
        numen = NumenClient(baseURL: url, tokenProvider: keychain)
        queue = EventQueue(storeURL: livingDir.appendingPathComponent("events.jsonl"), sink: numen)
        Task { await refreshTasks() }
    }

    func handleURL(_ url: URL) {
        if let token = try? keychain.handleCallbackURL(url) {
            loginPrompt = false
            _ = token
            Task { await refreshTasks() }
        }
    }

    func refreshTasks() async {
        do {
            let fetched = try await numen.listTasks()
            tasks = fetched
        } catch {
            // Soft-fail; offline mode still renders local state.
        }
    }

    func startNewTask() {
        newTaskState = .composing(text: "", runtime: .claudeCode)
    }

    func cancelNewTask() {
        newTaskState = .closed
    }

    func previewContext(text: String, runtime: AgentRuntime) async {
        do {
            let preview = try await numen.getContextPreview(task: text)
            let included = Set(preview.docs.map { $0.id })
            newTaskState = .previewing(preview: preview, runtime: runtime, included: included)
        } catch {
            await dispatch(name: text, runtime: runtime, includedDocIds: nil)
        }
    }

    func dispatch(name: String, runtime: AgentRuntime, includedDocIds: [String]?) async {
        newTaskState = .dispatching
        let req = CreateTaskRequest(
            name: name,
            description: name,
            runtime: runtime,
            docIds: includedDocIds
        )
        do {
            let task = try await numen.createTask(req)
            tasks.insert(task, at: 0)
            selectedTaskId = task.id
            startSubprocess(for: task)
        } catch {
            let local = LivingTask(
                id: UUID().uuidString,
                name: name,
                description: name,
                runtime: runtime,
                status: .running,
                orgId: "local",
                slug: slugify(name)
            )
            tasks.insert(local, at: 0)
            selectedTaskId = local.id
            startSubprocess(for: local)
        }
        newTaskState = .closed
    }

    func startSubprocess(for task: LivingTask) {
        do {
            let wt = try worktreeManager.provision(taskId: task.id, orgId: task.orgId, slug: task.slug)
            queue.enqueue(LivingEvent(taskId: task.id, kind: .worktreeSpawn, payload: ["path": AnyCodable(wt.path)]))
            let sp = AgentSubprocess(taskId: task.id, runtime: task.runtime)
            let cancellable = sp.lines.sink { [weak self] line in
                Task { @MainActor in
                    self?.lines[task.id, default: []].append(line)
                }
            }
            subscriptions[task.id] = cancellable
            subprocesses[task.id] = sp
            try sp.start(cwd: wt.path, args: [task.description], extraEnv: [
                "LIVING_MCP_URL": "\(numen.baseURL.absoluteString)/mcp",
                "LIVING_MCP_TOKEN": keychain.getToken() ?? ""
            ])
            queue.enqueue(LivingEvent(taskId: task.id, kind: .sessionStart))
            Task { await queue.flush() }
        } catch {
            lines[task.id, default: []].append(TerminalLine(kind: .error, text: "failed to spawn: \(error)"))
        }
    }

    func sendIntervention(taskId: String, text: String) {
        try? subprocesses[taskId]?.sendIntervention(text)
        queue.enqueue(LivingEvent(taskId: taskId, kind: .agentIntervention, payload: ["text": AnyCodable(text)]))
        Task { await queue.flush() }
    }

    var visibleTasks: [LivingTask] {
        if filter.isEmpty { return tasks }
        let f = filter.lowercased()
        return tasks.filter { $0.name.lowercased().contains(f) || $0.id.lowercased().contains(f) }
    }
}
