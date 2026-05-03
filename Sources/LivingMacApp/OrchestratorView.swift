// Three-pane orchestrator shell. Mint accent on dark, monospace UI.

import SwiftUI
import LivingMacCore

struct Theme {
    static let bg = Color(red: 0.07, green: 0.08, blue: 0.09)
    static let panel = Color(red: 0.10, green: 0.11, blue: 0.13)
    static let panelAlt = Color(red: 0.13, green: 0.14, blue: 0.16)
    static let border = Color.white.opacity(0.08)
    static let text = Color(red: 0.86, green: 0.89, blue: 0.91)
    static let textDim = Color(red: 0.55, green: 0.59, blue: 0.62)
    static let mint = Color(red: 0.43, green: 0.91, blue: 0.72)  // #6ee7b7
    static let red = Color(red: 0.95, green: 0.42, blue: 0.42)
    static let blue = Color(red: 0.50, green: 0.74, blue: 0.95)
    static let purple = Color(red: 0.74, green: 0.62, blue: 0.95)
    static let mono = Font.system(.body, design: .monospaced)
    static let monoSm = Font.system(.caption, design: .monospaced)
}

struct OrchestratorView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        HStack(spacing: 0) {
            SidebarView()
                .frame(width: store.sidebarWidth)
                .background(Theme.panel)

            ResizableDivider(
                width: Binding(
                    get: { store.sidebarWidth },
                    set: { store.setSidebarWidth($0) }
                ),
                min: 180, max: 420, side: .leadingPane
            )

            MiddlePane()
                .frame(maxWidth: .infinity)
                .background(Theme.bg)

            if store.rightPaneCollapsed {
                Divider().background(Theme.border)
                CollapsedWorktreeStrip()
                    .frame(width: 32)
                    .background(Theme.panel)
                    .transition(.move(edge: .trailing))
            } else {
                ResizableDivider(
                    width: Binding(
                        get: { store.rightPaneWidth },
                        set: { store.setRightPaneWidth($0) }
                    ),
                    min: 320, max: 900, side: .trailingPane
                )
                WorktreePane()
                    .frame(width: store.rightPaneWidth)
                    .background(Theme.panel)
                    .transition(.move(edge: .trailing))
            }
        }
        .background(Theme.bg)
        .foregroundColor(Theme.text)
        .font(Theme.mono)
        .sheet(isPresented: $store.loginPrompt) { LoginPromptView() }
        .sheet(isPresented: $store.showOnboarding) { OnboardingView() }
        .sheet(isPresented: $store.showAddProject) { AddProjectModal() }
        .sheet(isPresented: Binding(
            get: { store.archivePromptTaskId != nil },
            set: { if !$0 { store.dismissArchivePrompt() } }
        )) {
            if let id = store.archivePromptTaskId {
                ArchiveWorktreePrompt(taskId: id)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: store.rightPaneCollapsed)
    }
}

/// Thin strip shown on the right edge when the worktree pane is collapsed.
/// Click anywhere on the strip to expand. ⌘\ also still toggles.
struct CollapsedWorktreeStrip: View {
    @EnvironmentObject var store: AppStore
    @State private var hovering: Bool = false

    var body: some View {
        Button(action: { store.rightPaneCollapsed = false }) {
            VStack(spacing: 8) {
                Spacer()
                Text("⟨ worktree")
                    .font(Theme.monoSm)
                    .foregroundColor(hovering ? Theme.mint : Theme.textDim)
                    .rotationEffect(.degrees(-90))
                    .fixedSize()
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Expand worktree pane (⌘\\)")
    }
}

struct SidebarView: View {
    @EnvironmentObject var store: AppStore

    private var groups: [(String, [AppStore.SidebarSection])] {
        var dict: [String: [AppStore.SidebarSection]] = [:]
        var order: [String] = []
        for section in AppStore.SidebarSection.allCases {
            let key = section.groupTitle
            if dict[key] == nil { order.append(key) }
            dict[key, default: []].append(section)
        }
        return order.map { ($0, dict[$0] ?? []) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Circle().fill(Theme.mint).frame(width: 10, height: 10)
                Text("living").font(.system(.body, design: .monospaced).bold())
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)

            ProjectSwitcher()
                .padding(.horizontal, 12)

            ForEach(groups, id: \.0) { title, sections in
                sidebarGroup(title, sections: sections)
            }
            Spacer()
        }
    }

    private func sidebarGroup(_ title: String, sections: [AppStore.SidebarSection]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(Theme.monoSm)
                .foregroundColor(Theme.textDim)
                .padding(.horizontal, 16)
            ForEach(sections) { section in
                let active = store.selectedSection == section
                Button(action: { store.selectedSection = section }) {
                    HStack {
                        Text(section.label)
                            .foregroundColor(active ? Theme.mint : Theme.text)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                    .background(active ? Theme.panelAlt : Color.clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Compact project picker that lives at the top of the sidebar. Shows the
/// current project's name + chevron; click opens a Menu with all known
/// projects + an "Add Project…" entry.
struct ProjectSwitcher: View {
    @EnvironmentObject var store: AppStore
    @State private var hovering: Bool = false

    var body: some View {
        Menu {
            ForEach(store.projects) { project in
                Button {
                    Task { await store.selectProject(project.id) }
                } label: {
                    HStack {
                        Text(project.name)
                        if store.currentProjectId == project.id {
                            Spacer()
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
            if !store.projects.isEmpty { Divider() }
            Button("Add Project…") { store.showAddProject = true }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "folder")
                    .foregroundColor(store.currentProject == nil ? Theme.textDim : Theme.mint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.currentProject?.name ?? "No project")
                        .foregroundColor(store.currentProject == nil ? Theme.textDim : Theme.text)
                        .lineLimit(1)
                    if let p = store.currentProject {
                        Text(p.path.path)
                            .font(Theme.monoSm)
                            .foregroundColor(Theme.textDim)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else {
                        Text("click to add a git repo")
                            .font(Theme.monoSm)
                            .foregroundColor(Theme.textDim)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down")
                    .font(Theme.monoSm)
                    .foregroundColor(Theme.textDim)
            }
            .padding(8)
            .background(hovering ? Theme.panelAlt : Theme.panel)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.border, lineWidth: 1))
            .cornerRadius(4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .menuStyle(.borderlessButton)
        .onHover { hovering = $0 }
    }
}

struct TaskListPane: View {
    @EnvironmentObject var store: AppStore
    @FocusState private var filterFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                TextField("filter tasks…", text: $store.filter)
                    .textFieldStyle(.plain)
                    .font(Theme.mono)
                    .padding(8)
                    .background(Theme.panel)
                    .focused($filterFocused)
                Button(action: { store.startNewTask() }) {
                    Label("new task", systemImage: "plus")
                        .font(Theme.monoSm)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Theme.mint.opacity(0.18))
                .foregroundColor(Theme.mint)
                .cornerRadius(4)
                .disabled(store.currentProject == nil)
                .opacity(store.currentProject == nil ? 0.5 : 1)
            }
            .padding(12)

            NewTaskComposer()

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(store.visibleTasks) { task in
                        TaskRow(task: task, selected: store.selectedTaskId == task.id)
                            .onTapGesture { store.selectedTaskId = task.id }
                    }
                }
            }
        }
        .onChange(of: store.focusFilterRequest) { _ in filterFocused = true }
    }
}

struct TaskRow: View {
    let task: LivingTask
    let selected: Bool

    var statusColor: Color {
        switch task.status {
        case .running, .spawning: return Theme.blue
        case .done: return Theme.mint
        case .failed: return Theme.red
        case .queued: return Theme.textDim
        case .cancelled: return Theme.textDim
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Circle().fill(statusColor).frame(width: 8, height: 8)
            Text(String(task.id.prefix(8)))
                .foregroundColor(Theme.textDim)
            Text(task.name)
                .lineLimit(1)
            ShipBadge(taskId: task.id)
            Spacer()
            Text(task.runtime.rawValue)
                .font(Theme.monoSm)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Theme.panelAlt)
                .cornerRadius(3)
            Text("\(task.fetchCount) fetches")
                .font(Theme.monoSm)
                .foregroundColor(Theme.textDim)
            Text("\(task.elapsedSeconds)s")
                .font(Theme.monoSm)
                .foregroundColor(Theme.textDim)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(selected ? Theme.panel : Color.clear)
        .overlay(
            Rectangle().frame(height: 1).foregroundColor(Theme.border),
            alignment: .bottom
        )
    }
}

struct LoginPromptView: View {
    @EnvironmentObject var store: AppStore

    private var loginURL: URL? { AppStore.loginURL(for: store.apiBase) }
    private var hostLabel: String {
        let fb = AppStore.frontendBase(for: store.apiBase)
        guard let comps = URLComponents(string: fb), let host = comps.host else {
            return fb
        }
        if let port = comps.port { return "\(host):\(port)" }
        return host
    }

    var body: some View {
        VStack(spacing: 16) {
            Text("Connect Living to Numen").font(.headline)
            Text("Open ")
                .foregroundColor(Theme.textDim)
            + Text(hostLabel)
                .foregroundColor(Theme.mint)
                .font(.system(.body, design: .monospaced))
            + Text(" in your browser to grant access. After approval you will be returned here automatically.")
                .foregroundColor(Theme.textDim)
            if let url = loginURL {
                Link("Open \(hostLabel)", destination: url)
                    .font(.system(.body, design: .monospaced))
            } else {
                Text("Invalid API base in Settings (\u{2318},).")
                    .foregroundColor(Theme.red)
                    .font(Theme.monoSm)
            }
            Text("Tip: switch environment with \u{2318}, before logging in.")
                .font(Theme.monoSm)
                .foregroundColor(Theme.textDim)
        }
        .padding(40)
        .frame(width: 520, height: 260)
        .multilineTextAlignment(.center)
    }
}


/// Tiny indicator next to a sidebar task row showing PR/merge state.
/// Reads `AppStore.taskPullRequests[taskId]`. Hidden when no PR exists.
struct ShipBadge: View {
    let taskId: String
    @EnvironmentObject var store: AppStore

    private var pr: LivingPullRequest? { store.taskPullRequests[taskId] }

    var body: some View {
        if let pr = pr {
            icon(for: pr).help(pr.prUrl ?? pr.branchName)
        } else {
            EmptyView()
        }
    }

    @ViewBuilder
    private func icon(for pr: LivingPullRequest) -> some View {
        switch (pr.prState, pr.mergeStateStatus) {
        case (.merged, _):
            Image(systemName: "checkmark.seal.fill")
                .foregroundColor(Theme.purple).font(Theme.monoSm)
        case (.open, .clean):
            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(Theme.mint).font(Theme.monoSm)
        case (.open, .dirty):
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(Theme.red).font(Theme.monoSm)
        case (.open, .behind), (.open, .blocked):
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(Color.orange).font(Theme.monoSm)
        case (.open, .hasHooks):
            Image(systemName: "clock.fill")
                .foregroundColor(Theme.blue).font(Theme.monoSm)
        case (.draft, _):
            Image(systemName: "doc.fill")
                .foregroundColor(Theme.textDim).font(Theme.monoSm)
        default:
            EmptyView()
        }
    }
}


/// Post-merge prompt offering to archive the task's worktree. Reuses the
/// existing WorktreeManager.archive(id:) which runs `git worktree remove`.
struct ArchiveWorktreePrompt: View {
    let taskId: String
    @EnvironmentObject var store: AppStore

    private var task: LivingTask? { store.tasks.first { $0.id == taskId } }
    private var worktree: Worktree? { store.taskWorktrees[taskId] }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Archive worktree?")
                .font(.headline)
            if let task = task, let wt = worktree {
                Text("Task \"\(task.name)\" merged successfully.")
                    .font(Theme.monoSm).foregroundColor(Theme.textDim)
                Text("Worktree path: \(wt.path)")
                    .font(Theme.monoSm).foregroundColor(Theme.textDim)
                Text("Branch: \(wt.branch)")
                    .font(Theme.monoSm).foregroundColor(Theme.textDim)
            }
            Text("Archiving runs `git worktree remove --force` on this directory. The branch is preserved on origin.")
                .font(Theme.monoSm).foregroundColor(Theme.textDim)
            HStack {
                Spacer()
                Button("Keep") { store.dismissArchivePrompt() }
                    .keyboardShortcut(.cancelAction)
                Button("Archive Now") { store.archiveWorktreeFromPrompt(taskId) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}
