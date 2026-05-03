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
    @Published var rightPaneTab: RightPaneTab = .events
    @Published var newTaskState: NewTaskState = .closed
    @Published var lines: [String: [TerminalLine]] = [:]
    @Published var filter: String = ""
    @Published var focusFilterRequest: UUID = UUID()
    @Published var loginPrompt: Bool = false
    @Published var runtimes: [AgentRuntime: RuntimeInfo] = [:]
    @Published var showOnboarding: Bool = false
    @Published var selectedSection: SidebarSection = .tasks
    @Published var currentOrgId: String?
    @Published var orgs: [OrgSummary] = []
    @Published var wikiLanding: WikiLanding?
    @Published var wikiLandingError: String?
    @Published var wikiLandingLoading: Bool = false
    @Published var openFeatureSlug: String?
    @Published var openConceptSlug: String?
    @Published var featureDetail: WikiFeatureDetail?
    @Published var featureDetailLoading: Bool = false
    @Published var featureDetailError: String?
    @Published var conceptDetail: WikiConceptDetail?
    @Published var conceptDetailLoading: Bool = false
    @Published var conceptDetailError: String?
    @Published var wikiGenerating: Bool = false
    @Published private(set) var apiBase: String

    @Published private(set) var projects: [Project] = []
    @Published private(set) var currentProjectId: String?
    @Published var showAddProject: Bool = false

    /// Per-task terminal sessions. The first entry is always the `.agent`
    /// session (the spawned runtime); subsequent entries are user-opened
    /// `.shell` sessions. Closing a tab removes its session. Sessions are
    /// not persisted across app launches — tmux integration is v0+1.
    @Published var terminalSessions: [String: [TerminalSession]] = [:]
    @Published var activeSessionId: [String: String] = [:]
    /// cwd for each task, captured when the agent subprocess starts. Used as
    /// the working directory for `+` shell sessions opened later.
    var taskCwds: [String: URL] = [:]

    @Published var sidebarWidth: CGFloat = AppStore.loadCGFloat(key: AppStore.sidebarWidthKey, default: 240)
    @Published var rightPaneWidth: CGFloat = AppStore.loadCGFloat(key: AppStore.rightPaneWidthKey, default: 520)

    static let sidebarWidthKey = "livingSidebarWidth"
    static let rightPaneWidthKey = "livingRightPaneWidth"

    private static func loadCGFloat(key: String, default fallback: CGFloat) -> CGFloat {
        let v = UserDefaults.standard.double(forKey: key)
        return v > 0 ? CGFloat(v) : fallback
    }

    func setSidebarWidth(_ w: CGFloat) {
        sidebarWidth = w
        UserDefaults.standard.set(Double(w), forKey: AppStore.sidebarWidthKey)
    }
    func setRightPaneWidth(_ w: CGFloat) {
        rightPaneWidth = w
        UserDefaults.standard.set(Double(w), forKey: AppStore.rightPaneWidthKey)
    }

    /// Worktree provisioning record per task — surfaces branch + repoRoot
    /// to the task-detail tabs (header, diff base, files).
    @Published var taskWorktrees: [String: Worktree] = [:]

    /// PR/merge state per task. Populated as the user drives the Ship tab
    /// (Push & Open PR, Merge, Local Merge), and refreshed by the
    /// background poller every 30s for any task whose PR is still open.
    @Published var taskPullRequests: [String: LivingPullRequest] = [:]

    /// Cached gh auth status. nil until first refresh; updated when the user
    /// opens the Ship tab and after a successful gh auth login.
    @Published var ghAuth: GhAuthState?

    /// Drives the post-merge "Archive worktree?" sheet. nil = not showing.
    @Published var archivePromptTaskId: String?

    static let apiBaseUserDefaultsKey = "livingApiBase"
    static let onboardingDismissedKey = "livingHasOnboarded"
    static let apiBaseDefault = "https://numen.team"
    static let apiBaseLocalhost = "http://localhost:8001"
    static let selectedProjectIdKey = "livingSelectedProjectId"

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

    /// Keychain account suffixed with the API host so cloud and localhost
    /// have independent token slots. Switching environments from the Settings
    /// UI does not trample tokens for the other side.
    static func keychainAccount(for apiBase: String) -> String {
        let host = URL(string: apiBase)?.host ?? "default"
        let port = URL(string: apiBase)?.port.map { ":\($0)" } ?? ""
        return "mcp-api-key:\(host)\(port)"
    }

    /// Frontend base URL for the SSO flow. The backend\'s
    /// ``/api/living/auth/mac`` endpoint requires an authenticated user, so
    /// we route the browser through the Numen frontend page at
    /// ``/auth/living-mac`` instead. That page is wrapped by ``AuthGuard``,
    /// which handles login if needed, then calls the API and bridges to the
    /// ``living://`` URL scheme.
    ///
    /// Resolution: explicit ``UserDefaults["livingFrontendBase"]`` override,
    /// else swap the backend port (8001/8000) for the Vite host port (5173)
    /// when on localhost, else assume frontend shares the API host (true for
    /// the cloud deployment at numen.team).
    static let frontendBaseUserDefaultsKey = "livingFrontendBase"

    static func frontendBase(for apiBase: String) -> String {
        if let stored = UserDefaults.standard.string(forKey: frontendBaseUserDefaultsKey),
           !stored.isEmpty {
            return stored
        }
        guard var components = URLComponents(string: apiBase) else { return apiBase }
        if let port = components.port, port == 8001 || port == 8000 {
            components.port = 5173
            return components.string ?? apiBase
        }
        return apiBase
    }

    /// Browser URL the user opens to log in to the Mac app. Hits the Numen
    /// frontend\'s ``/auth/living-mac`` page, which after authentication
    /// redirects via the ``living://auth/callback?token=...`` scheme.
    static func loginURL(for apiBase: String) -> URL? {
        let fb = frontendBase(for: apiBase)
        let trimmed = fb.hasSuffix("/") ? String(fb.dropLast()) : fb
        return URL(string: "\(trimmed)/auth/living-mac")
    }

    enum SidebarSection: String, CaseIterable, Identifiable {
        case tasks
        case livingPRD
        case connections
        case eventLog
        case sessions
        case settings

        public var id: String { rawValue }
        public var label: String {
            switch self {
            case .tasks: return "Tasks"
            case .livingPRD: return "Living PRD"
            case .connections: return "Connections"
            case .eventLog: return "Event log"
            case .sessions: return "Sessions"
            case .settings: return "Settings"
            }
        }
        public var groupTitle: String {
            switch self {
            case .tasks, .livingPRD, .connections: return "Workspace"
            case .eventLog, .sessions: return "Activity"
            case .settings: return "Account"
            }
        }
    }

    /// Right-pane "view" tabs, after the terminal sessions zone. Lane B
    /// dropped the `.terminal` case (terminals are their own dynamic zone)
    /// and added `.events` as the placeholder Lane C will fill.
    enum RightPaneTab: String, CaseIterable, Identifiable {
        case context, files, diff, events, ship
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
    }

    enum NewTaskState: Equatable {
        case closed
        case composing(text: String, runtime: AgentRuntime)
        case previewing(preview: ContextPreview, runtime: AgentRuntime, included: Set<String>)
        case dispatching
    }

    private let keychainBackend: KeychainBackend
    private var keychain: KeychainAuth
    private var numen: NumenClient
    private var queue: EventQueue
    private let livingDir: URL
    private let worktreeManager: WorktreeManager
    let mergeService: MergeService = MergeService()
    private var prPollerTask: Task<Void, Never>?
    private let database: Database?
    let projectStore: ProjectStore?
    private var subprocesses: [String: AgentSubprocess] = [:]
    private var subscriptions: [String: AnyCancellable] = [:]
    private var projectStoreSubscription: AnyCancellable?

    init() {
        let backend: KeychainBackend
        #if canImport(Security)
        backend = SecKeychainBackend()
        #else
        backend = InMemoryKeychainBackend()
        #endif
        self.keychainBackend = backend

        let initial = AppStore.resolveInitialApiBase()
        self.apiBase = initial
        self.keychain = KeychainAuth(
            account: AppStore.keychainAccount(for: initial),
            backend: backend
        )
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
        let worktreeRoot = home
            .appendingPathComponent(".living", isDirectory: true)
            .appendingPathComponent("worktrees", isDirectory: true)
        self.worktreeManager = WorktreeManager(
            config: WorktreeManagerConfig(rootDir: worktreeRoot)
        )

        try? worktreeManager.reconcile()

        // GRDB-backed project store. If init fails (rare — usually permissions
        // on Application Support), proceed with `database = nil`; the UI gates
        // dispatch on `currentProject != nil`, so the user just sees the
        // "Add a project" CTA and a console warning.
        let dbURL = Database.defaultURL()
        let db: Database?
        do {
            db = try Database(url: dbURL)
        } catch {
            db = nil
            NSLog("Living: failed to open SQLite at \(dbURL.path): \(error)")
        }
        self.database = db
        self.projectStore = db.map { ProjectStore(database: $0) }

        // One-time migration: pre-PR-2 builds stored a single token under
        // the legacy ``mcp-api-key`` account. Move it to the cloud slot
        // (``mcp-api-key:numen.team``) so users do not re-login after the
        // per-host accounts ship.
        AppStore.migrateLegacyToken(backend: backend)

        // Cache resolved CLI paths once at startup so .app-bundle launches
        // (which lack the user's shell PATH) can still spawn agents.
        let detected = RuntimeDetector.detectAll()
        runtimes = detected
        let hasOnboarded = UserDefaults.standard.bool(forKey: AppStore.onboardingDismissedKey)
        let missingSupported = RuntimeDetector.supportedRuntimes.contains { (detected[$0]?.path) == nil }
        // Initial onboarding decision; refined after projects load below.
        showOnboarding = !hasOnboarded && missingSupported

        currentProjectId = UserDefaults.standard.string(forKey: AppStore.selectedProjectIdKey)

        if let store = projectStore {
            projectStoreSubscription = store.$projects
                .receive(on: RunLoop.main)
                .sink { [weak self] list in
                    guard let self = self else { return }
                    self.projects = list
                    // If the persisted selection no longer exists, fall back
                    // to the most-recently-used project.
                    if let id = self.currentProjectId, list.contains(where: { $0.id == id }) == false {
                        self.currentProjectId = list.first?.id
                        UserDefaults.standard.set(self.currentProjectId, forKey: AppStore.selectedProjectIdKey)
                    } else if self.currentProjectId == nil {
                        self.currentProjectId = list.first?.id
                        if self.currentProjectId != nil {
                            UserDefaults.standard.set(self.currentProjectId, forKey: AppStore.selectedProjectIdKey)
                        }
                    }
                    // Refine onboarding now that we know whether projects
                    // exist — first-launch users with no projects also see
                    // the project step, even if runtimes are present.
                    if !hasOnboarded && (missingSupported || list.isEmpty) {
                        self.showOnboarding = true
                    }
                }
            Task { try? await store.reload() }
        }

        if keychain.getToken() == nil {
            loginPrompt = true
        } else {
            Task { await refreshOrgs() }
        }

        startPrPoller()
    }

    private static func migrateLegacyToken(backend: KeychainBackend) {
        let legacyService = KeychainAuth.defaultService
        let legacyAccount = KeychainAuth.defaultAccount
        let cloudAccount = AppStore.keychainAccount(for: AppStore.apiBaseDefault)
        guard let legacyToken = backend.get(service: legacyService, account: legacyAccount),
              !legacyToken.isEmpty else {
            return
        }
        if backend.get(service: legacyService, account: cloudAccount) == nil {
            try? backend.set(service: legacyService, account: cloudAccount, value: legacyToken)
        }
        try? backend.delete(service: legacyService, account: legacyAccount)
    }

    /// Switch the API target. Persists to UserDefaults, rebuilds KeychainAuth
    /// (so the per-host token slot is loaded), NumenClient, and EventQueue,
    /// then refreshes against the new endpoint. If the new endpoint has no
    /// stored token, surface the login prompt.
    ///
    /// Already-running agent subprocesses keep their original MCP URL +
    /// token — they were spawned with both baked into env, and yanking
    /// the rug mid-run is worse than letting them finish on the old endpoint.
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
        keychain = KeychainAuth(
            account: AppStore.keychainAccount(for: trimmed),
            backend: keychainBackend
        )
        numen = NumenClient(baseURL: url, tokenProvider: keychain)
        queue = EventQueue(storeURL: livingDir.appendingPathComponent("events.jsonl"), sink: numen)
        loginPrompt = (keychain.getToken() == nil)
        currentOrgId = nil
        orgs = []
        wikiLanding = nil
        Task {
            await refreshOrgs()
            await refreshTasks()
        }
    }

    func handleURL(_ url: URL) {
        if let token = try? keychain.handleCallbackURL(url) {
            loginPrompt = false
            _ = token
            Task {
                await refreshOrgs()
                await refreshTasks()
            }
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

    /// Loads the user's orgs and pins currentOrgId to the first one. Mac app
    /// has no org-switcher yet — first org is "active org" for wiki calls.
    /// Captures any error so PRD callers can surface it instead of falling
    /// back to a generic "no org" message that the user cannot act on.
    @discardableResult
    func refreshOrgs() async -> String? {
        do {
            let list = try await numen.listOrgs()
            orgs = list
            if currentOrgId == nil { currentOrgId = list.first?.id }
            return nil
        } catch NumenClientError.missingToken {
            return "Sign in to load your orgs."
        } catch NumenClientError.unauthorized {
            return "Sign in expired. Sign in again to load your orgs."
        } catch {
            return describe(error)
        }
    }

    func refreshWikiLanding() async {
        var orgError: String?
        if currentOrgId == nil {
            orgError = await refreshOrgs()
        }
        guard let org = currentOrgId else {
            // Surface the actual reason orgs could not be loaded so the user
            // can act on it (sign in, switch env). Fallback message only fires
            // when the call succeeded but the user belongs to no org.
            wikiLandingError = orgError
                ?? "This account is not a member of any org yet."
            return
        }
        wikiLandingLoading = true
        wikiLandingError = nil
        defer { wikiLandingLoading = false }
        do {
            wikiLanding = try await numen.getWikiLanding(orgId: org)
        } catch NumenClientError.notFound {
            wikiLandingError = "Wiki has not been generated yet."
        } catch {
            wikiLandingError = describe(error)
        }
    }

    /// Re-open the SSO login sheet from places like the PRD error pane,
    /// without forcing the user to quit/relaunch.
    func showLoginPrompt() {
        loginPrompt = true
    }

    func openFeature(slug: String) {
        openFeatureSlug = slug
        openConceptSlug = nil
        Task { await loadFeatureDetail(slug: slug) }
    }

    func openConcept(slug: String) {
        openConceptSlug = slug
        openFeatureSlug = nil
        Task { await loadConceptDetail(slug: slug) }
    }

    func closeWikiDetail() {
        openFeatureSlug = nil
        openConceptSlug = nil
        featureDetail = nil
        conceptDetail = nil
        featureDetailError = nil
        conceptDetailError = nil
    }

    private func loadFeatureDetail(slug: String) async {
        guard let org = currentOrgId else { return }
        featureDetailLoading = true
        featureDetailError = nil
        defer { featureDetailLoading = false }
        do {
            featureDetail = try await numen.getWikiFeature(orgId: org, slug: slug)
        } catch NumenClientError.notFound {
            featureDetailError = "Feature not found."
        } catch {
            featureDetailError = describe(error)
        }
    }

    private func loadConceptDetail(slug: String) async {
        guard let org = currentOrgId else { return }
        conceptDetailLoading = true
        conceptDetailError = nil
        defer { conceptDetailLoading = false }
        do {
            conceptDetail = try await numen.getWikiConcept(orgId: org, slug: slug)
        } catch NumenClientError.notFound {
            conceptDetailError = "Concept not found."
        } catch {
            conceptDetailError = describe(error)
        }
    }

    func regenerateWiki() {
        guard let org = currentOrgId else { return }
        wikiGenerating = true
        Task {
            defer { Task { @MainActor in self.wikiGenerating = false } }
            _ = try? await numen.generateWiki(orgId: org)
            await refreshWikiLanding()
        }
    }

    private func describe(_ error: Error) -> String {
        if let e = error as? NumenClientError {
            switch e {
            case .missingToken: return "Sign in required."
            case .unauthorized: return "Not authorized for this org."
            case .notFound: return "Not found."
            case .offline: return "Offline."
            case .server(let s, _): return "Server error \(s)."
            case .decoding(let m): return "Bad response: \(m)"
            case .transport(let m): return "Network error: \(m)"
            }
        }
        return error.localizedDescription
    }

    // MARK: - Projects

    var currentProject: Project? {
        guard let id = currentProjectId else { return nil }
        return projects.first { $0.id == id }
    }

    /// Pick a project as the dispatch target. Persists across launches and
    /// bumps `lastUsedAt` so it sorts to the top of the switcher next time.
    func selectProject(_ id: String) async {
        currentProjectId = id
        UserDefaults.standard.set(id, forKey: AppStore.selectedProjectIdKey)
        if let store = projectStore {
            try? await store.touch(id: id)
        }
    }

    func addProject(_ project: Project) async throws {
        guard let store = projectStore else {
            throw NSError(domain: "Living", code: -1, userInfo: [NSLocalizedDescriptionKey: "Project database unavailable."])
        }
        try await store.add(project)
        await selectProject(project.id)
    }

    func removeProject(id: String) async throws {
        guard let store = projectStore else { return }
        try await store.remove(id: id)
        if currentProjectId == id {
            currentProjectId = projects.first?.id
            UserDefaults.standard.set(currentProjectId, forKey: AppStore.selectedProjectIdKey)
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
        guard currentProject != nil else {
            // UI should also block this path; defensive return keeps us from
            // spawning into a meaningless cwd.
            newTaskState = .closed
            showAddProject = true
            return
        }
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
        guard let project = currentProject else {
            lines[task.id, default: []].append(
                TerminalLine(kind: .error,
                             text: "No project selected. Add a project first (sidebar header → Add Project)."))
            return
        }
        do {
            let wt = try worktreeManager.provision(taskId: task.id, project: project, slug: task.slug)
            queue.enqueue(LivingEvent(taskId: task.id, kind: .worktreeSpawn, payload: ["path": AnyCodable(wt.path)]))
            let cwdURL = URL(fileURLWithPath: wt.path)
            taskCwds[task.id] = cwdURL
            taskWorktrees[task.id] = wt
            let sp = AgentSubprocess(taskId: task.id, runtime: task.runtime)
            let cancellable = sp.lines.sink { [weak self] line in
                Task { @MainActor in
                    self?.lines[task.id, default: []].append(line)
                }
            }
            subscriptions[task.id] = cancellable
            subprocesses[task.id] = sp
            let resolved = runtimes[task.runtime]?.path
            if resolved == nil {
                lines[task.id, default: []].append(
                    TerminalLine(kind: .error,
                                 text: "\(task.runtime.displayName) CLI not found. Open onboarding to install or rescan.")
                )
                return
            }
            try sp.start(
                cwd: wt.path,
                args: [task.description],
                extraEnv: [
                    "LIVING_MCP_URL": "\(numen.baseURL.absoluteString)/mcp",
                    "LIVING_MCP_TOKEN": keychain.getToken() ?? ""
                ],
                executablePath: resolved
            )
            queue.enqueue(LivingEvent(taskId: task.id, kind: .sessionStart))
            // Bind the agent's PTY to a TerminalSession the WorktreePane
            // renders. PTY handles spawn synchronously inside `sp.start`,
            // so `sp.pty` is set by the time we get here.
            if let pty = sp.pty {
                let session = TerminalSession(kind: .agent, label: "agent",
                                              pty: pty, cwd: cwdURL)
                terminalSessions[task.id, default: []].append(session)
                if activeSessionId[task.id] == nil {
                    activeSessionId[task.id] = session.id
                }
            }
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

    /// True when the current API base has a stored token in Keychain.
    /// View layer uses this to render auth state per environment.
    var hasTokenForCurrentEnv: Bool {
        keychain.getToken() != nil
    }

    func reScanRuntimes() {
        runtimes = RuntimeDetector.detectAll()
    }

    func dismissOnboarding() {
        UserDefaults.standard.set(true, forKey: AppStore.onboardingDismissedKey)
        showOnboarding = false
    }

    /// Re-open onboarding from the menu even after first-launch dismissal.
    func openOnboarding() {
        runtimes = RuntimeDetector.detectAll()
        showOnboarding = true
    }


    /// Fetches structured backend events for a task (`/api/living/tasks/{id}/events`).
    /// Returns an empty array if the call fails — the local `lines` sidecar is
    /// the primary surface; remote events are nice-to-have.
    func fetchTaskEvents(taskId: String) async throws -> [LivingEvent] {
        do {
            return try await numen.taskEvents(taskId: taskId)
        } catch {
            return []
        }
    }

    var visibleTasks: [LivingTask] {
        if filter.isEmpty { return tasks }
        let f = filter.lowercased()
        return tasks.filter { $0.name.lowercased().contains(f) || $0.id.lowercased().contains(f) }
    }

    // MARK: - Terminal sessions

    /// Open a new interactive shell session inside the task's worktree cwd.
    /// Spawns `$SHELL -i -l` (default `/bin/zsh`) with the minimum env
    /// needed for a usable prompt.
    @discardableResult
    func openShellSession(taskId: String) -> TerminalSession? {
        #if canImport(AppKit)
        guard let cwd = taskCwds[taskId] else { return nil }
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let env = AppStore.shellEnv()
        let pty = PTYProcess(id: UUID().uuidString)
        pty.start(executable: shell, args: ["-i", "-l"], cwd: cwd, env: env)
        let count = (terminalSessions[taskId]?.filter { $0.kind == .shell }.count ?? 0) + 1
        let session = TerminalSession(kind: .shell, label: "shell \(count)",
                                      pty: pty, cwd: cwd)
        terminalSessions[taskId, default: []].append(session)
        activeSessionId[taskId] = session.id
        return session
        #else
        return nil
        #endif
    }

    /// Close (and terminate) a shell session. Agent sessions are left in
    /// place — closing them = killing the task, which is a different action.
    func closeSession(taskId: String, sessionId: String) {
        guard var list = terminalSessions[taskId] else { return }
        guard let idx = list.firstIndex(where: { $0.id == sessionId }) else { return }
        let session = list[idx]
        if session.kind == .agent { return }  // protected
        #if canImport(AppKit)
        session.pty.terminate()
        #endif
        list.remove(at: idx)
        terminalSessions[taskId] = list
        if activeSessionId[taskId] == sessionId {
            activeSessionId[taskId] = list.first?.id
        }
    }

    func setActiveSession(taskId: String, sessionId: String) {
        activeSessionId[taskId] = sessionId
    }

    func teardownSessions(taskId: String) {
        #if canImport(AppKit)
        for session in terminalSessions[taskId] ?? [] {
            session.pty.terminate()
        }
        #endif
        terminalSessions[taskId] = nil
        activeSessionId[taskId] = nil
        taskCwds[taskId] = nil
    }

    // MARK: - Ship / merge actions

    /// Refresh the gh auth status. Called when the Ship tab appears.
    func refreshGhAuth() async {
        let state = await mergeService.checkGhAuth()
        ghAuth = state
    }

    /// Returns the resolved owner/repo slug for the worktree's origin remote,
    /// or nil if the remote URL is unparseable. Reads via SystemCommandRunner
    /// off-main; safe to call from the main actor.
    nonisolated func repoSlug(for worktree: Worktree) async -> String? {
        try? await Task.detached(priority: .userInitiated) { [worktree] in
            try MergeService().repoSlug(worktree: worktree)
        }.value
    }

    /// Default base branch as known to git: `git symbolic-ref refs/remotes/origin/HEAD`.
    /// Falls back to "main".
    nonisolated func defaultBaseBranch(for worktree: Worktree) async -> String {
        await Task.detached(priority: .userInitiated) { [worktree] in
            MergeService().defaultBaseBranch(worktree: worktree)
        }.value
    }

    /// Push the worktree branch + open PR via gh. On success records both
    /// events with Numen and stashes the returned LivingPullRequest in
    /// taskPullRequests so the UI flips to "open" state immediately.
    func pushAndOpenPullRequest(
        taskId: String,
        baseBranch: String,
        title: String,
        body: String,
        draft: Bool
    ) async throws {
        guard let wt = taskWorktrees[taskId] else { return }
        let sha = try await mergeService.pushBranch(worktree: wt)
        try? await numen.recordBranchPushed(taskId: taskId, branchName: wt.branch, commitSha: sha)
        let ref = try await mergeService.createPullRequest(
            worktree: wt,
            baseBranch: baseBranch,
            title: title,
            body: body,
            draft: draft
        )
        let updated = try await numen.upsertPullRequest(
            taskId: taskId,
            branchName: wt.branch,
            baseBranch: baseBranch,
            provider: .github,
            prNumber: ref.number,
            prUrl: ref.url,
            commitHeadSha: ref.headSha,
            draft: draft
        )
        taskPullRequests[taskId] = updated
    }

    /// Polls a single PR's state from gh and patches Numen accordingly.
    /// Used by the background poller and the manual "Refresh" button on
    /// the Ship tab.
    func refreshPullRequestState(taskId: String) async {
        guard let wt = taskWorktrees[taskId],
              let pr = taskPullRequests[taskId],
              let prNumber = pr.prNumber else { return }
        let slug: String
        do {
            slug = try mergeService.repoSlug(worktree: wt)
        } catch {
            return
        }
        let state: PullRequestState
        do {
            state = try await mergeService.fetchPullRequestState(repoSlug: slug, prNumber: prNumber)
        } catch {
            return
        }
        // Map gh's UPPERCASE state to our lowercase enum values.
        let mappedState = LivingPrState(rawValue: state.state.lowercased()) ?? pr.prState
        let mappedMerge = LivingMergeStateStatus(rawValue: state.mergeStateStatus.lowercased())
            ?? .unknown
        if mappedState == pr.prState
            && mappedMerge == pr.mergeStateStatus
            && state.headRefOid == (pr.commitHeadSha ?? "") {
            return  // no change; skip the round trip
        }
        do {
            let updated = try await numen.updatePullRequest(
                taskId: taskId,
                prState: mappedState,
                mergeStateStatus: mappedMerge,
                commitHeadSha: state.headRefOid
            )
            taskPullRequests[taskId] = updated
        } catch {
            // Best-effort; UI continues to render the cached PR.
        }
    }

    /// Merge the PR via gh, record the merge with Numen, prompt for archive.
    func mergePullRequest(taskId: String, strategy: LivingMergeStrategy) async throws {
        guard let wt = taskWorktrees[taskId],
              let pr = taskPullRequests[taskId],
              let prNumber = pr.prNumber else { return }
        let slug = try mergeService.repoSlug(worktree: wt)
        try await mergeService.mergePullRequest(repoSlug: slug, prNumber: prNumber, strategy: strategy)
        let mergedSha: String
        if let cached = pr.commitHeadSha {
            mergedSha = cached
        } else {
            mergedSha = try mergeService.headSha(worktreePath: wt.path)
        }
        let updated = try await numen.recordMerge(
            taskId: taskId,
            strategy: strategy,
            mergedCommitSha: mergedSha
        )
        taskPullRequests[taskId] = updated
        archivePromptTaskId = taskId
    }

    /// Run a local merge directly into the host repo's base branch. Records
    /// the merge with Numen as provider=local (creates the PR row implicitly
    /// via the upsert step so /merge has a row to mutate).
    func runLocalMerge(
        taskId: String,
        baseBranch: String,
        strategy: LivingMergeStrategy,
        commitMessage: String
    ) async throws {
        guard let wt = taskWorktrees[taskId] else { return }
        // The /merge endpoint expects a pull-request row to exist (provider
        // can be local). Upsert one before merging so the call below succeeds.
        let pr = try await numen.upsertPullRequest(
            taskId: taskId,
            branchName: wt.branch,
            baseBranch: baseBranch,
            provider: .local,
            prNumber: nil,
            prUrl: nil,
            commitHeadSha: nil,
            draft: false
        )
        taskPullRequests[taskId] = pr
        let mergedSha = try await mergeService.localMerge(
            worktree: wt,
            baseBranch: baseBranch,
            strategy: strategy,
            commitMessage: commitMessage
        )
        let updated = try await numen.recordMerge(
            taskId: taskId,
            strategy: strategy,
            mergedCommitSha: mergedSha
        )
        taskPullRequests[taskId] = updated
        archivePromptTaskId = taskId
    }

    /// Archive the worktree from the post-merge prompt. Reuses the existing
    /// WorktreeManager.archive(id:) which already runs `git worktree remove`.
    func archiveWorktreeFromPrompt(_ taskId: String) {
        try? worktreeManager.archive(id: taskId)
        var wt = taskWorktrees[taskId]
        wt?.state = .archived
        wt?.archivedAt = Date()
        if let updated = wt {
            taskWorktrees[taskId] = updated
        }
        archivePromptTaskId = nil
    }

    func dismissArchivePrompt() {
        archivePromptTaskId = nil
    }

    // MARK: - PR background poller

    private func startPrPoller() {
        prPollerTask?.cancel()
        prPollerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30 * 1_000_000_000)
                guard let self = self else { return }
                let openPrTaskIds = await MainActor.run { () -> [String] in
                    self.taskPullRequests
                        .filter { $0.value.prState == .open || $0.value.prState == .draft }
                        .map { $0.key }
                }
                for taskId in openPrTaskIds {
                    await self.refreshPullRequestState(taskId: taskId)
                }
            }
        }
    }

    private static func shellEnv() -> [String: String] {
        let parent = ProcessInfo.processInfo.environment
        var env: [String: String] = [
            "TERM": "xterm-256color",
            "LANG": parent["LANG"] ?? "en_US.UTF-8",
            "PATH": parent["PATH"] ?? "/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin",
        ]
        for k in ["HOME", "USER", "LOGNAME", "SHELL"] {
            if let v = parent[k] { env[k] = v }
        }
        return env
    }
}
