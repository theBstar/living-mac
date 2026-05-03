// Right-pane worktree view: task-detail header, split tab bar (terminal
// sessions on the left, view tabs on the right), tab content, and the
// intervention input footer when the agent session is active.
//
// Lane B: terminals are real PTYs (SwiftTerm). The "+" button opens a new
// `$SHELL -i -l` session inside the same worktree cwd.
// Lane C: TaskDetailHeader + Files / Diff / Events tabs replace the
// "coming soon" placeholders.

import SwiftUI
import LivingMacCore

struct WorktreePane: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        VStack(spacing: 0) {
            if let task = selectedTask {
                TaskDetailHeader(task: task)
                Divider().background(Theme.border)
            }
            tabBar
            Divider().background(Theme.border)
            content
            if showInterventionFooter {
                Divider().background(Theme.border)
                InterventionInput()
            }
        }
    }

    private var selectedTask: LivingTask? {
        guard let id = store.selectedTaskId else { return nil }
        return store.tasks.first { $0.id == id }
    }

    private var sessions: [TerminalSession] {
        guard let id = store.selectedTaskId else { return [] }
        return store.terminalSessions[id] ?? []
    }

    private var activeSession: TerminalSession? {
        guard let id = store.selectedTaskId,
              let sid = store.activeSessionId[id] else { return nil }
        return sessions.first { $0.id == sid }
    }

    private var showInterventionFooter: Bool {
        activeSession?.kind == .agent
    }

    @ViewBuilder
    private var tabBar: some View {
        HStack(spacing: 0) {
            // Terminal sessions zone (dynamic).
            ForEach(sessions) { session in
                SessionTabButton(session: session)
            }
            Button(action: openShell) {
                Image(systemName: "plus")
                    .font(Theme.monoSm)
                    .padding(.horizontal, 10).padding(.vertical, 10)
                    .foregroundColor(Theme.textDim)
            }
            .buttonStyle(.plain)
            .help("New shell in this worktree")
            .disabled(store.selectedTaskId == nil || (store.taskCwds[store.selectedTaskId ?? ""]) == nil)

            Spacer(minLength: 12)

            // View tabs zone (static).
            ForEach(AppStore.RightPaneTab.allCases) { tab in
                Button(action: {
                    store.rightPaneTab = tab
                    if let id = store.selectedTaskId {
                        // Selecting a view tab clears terminal-session focus
                        // (renders the view content instead of a PTY).
                        store.activeSessionId[id] = nil
                    }
                }) {
                    Text(tab.label)
                        .font(Theme.monoSm)
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .foregroundColor(isActiveView(tab) ? Theme.mint : Theme.textDim)
                        .background(isActiveView(tab) ? Theme.panelAlt : Color.clear)
                }
                .buttonStyle(.plain)
            }

            Button(action: { store.rightPaneCollapsed = true }) {
                Image(systemName: "sidebar.right")
                    .foregroundColor(Theme.textDim)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 10)
        }
    }

    private func isActiveView(_ tab: AppStore.RightPaneTab) -> Bool {
        guard activeSession == nil else { return false }
        return store.rightPaneTab == tab
    }

    private func openShell() {
        guard let id = store.selectedTaskId else { return }
        _ = store.openShellSession(taskId: id)
    }

    @ViewBuilder
    private var content: some View {
        if let id = store.selectedTaskId {
            if let session = activeSession {
                PTYTerminalView(pty: session.pty)
                    .background(Theme.bg)
            } else {
                switch store.rightPaneTab {
                case .files:   TaskFilesTab(taskId: id)
                case .diff:    TaskDiffTab(taskId: id)
                case .events:  TaskEventLogTab(taskId: id)
                case .context: contextPlaceholder()
                case .ship:    TaskShipTab(taskId: id)
                }
            }
        } else {
            placeholder("no task selected")
        }
    }

    private func contextPlaceholder() -> some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 28)).foregroundColor(Theme.textDim)
            Text("Context fetched by the agent will land here")
                .font(Theme.monoSm).foregroundColor(Theme.textDim)
            Text("wired in a follow-up")
                .font(Theme.monoSm).foregroundColor(Theme.mint)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Theme.mint.opacity(0.12)).cornerRadius(3)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func placeholder(_ s: String) -> some View {
        VStack {
            Spacer()
            Text(s).foregroundColor(Theme.textDim).font(Theme.monoSm)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct SessionTabButton: View {
    @EnvironmentObject var store: AppStore
    let session: TerminalSession
    @State private var hovering: Bool = false

    private var isActive: Bool {
        guard let id = store.selectedTaskId else { return false }
        return store.activeSessionId[id] == session.id
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: session.kind == .agent ? "wand.and.stars" : "terminal")
                .font(Theme.monoSm)
                .foregroundColor(isActive ? Theme.mint : Theme.textDim)
            Text(session.label)
                .font(Theme.monoSm)
                .foregroundColor(isActive ? Theme.mint : Theme.textDim)
            if hovering && session.kind == .shell {
                Button(action: closeSelf) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9))
                        .foregroundColor(Theme.textDim)
                }
                .buttonStyle(.plain)
                .help("Close shell")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 10)
        .background(isActive ? Theme.panelAlt : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture { activate() }
        .onHover { hovering = $0 }
    }

    private func activate() {
        guard let id = store.selectedTaskId else { return }
        store.setActiveSession(taskId: id, sessionId: session.id)
    }

    private func closeSelf() {
        guard let id = store.selectedTaskId else { return }
        store.closeSession(taskId: id, sessionId: session.id)
    }
}

struct InterventionInput: View {
    @EnvironmentObject var store: AppStore
    @State var text: String = ""

    var body: some View {
        HStack {
            Text("›").foregroundColor(Theme.mint)
            TextField("intervene…", text: $text)
                .textFieldStyle(.plain)
                .font(Theme.mono)
                .onSubmit { send() }
            Button(action: send) { Image(systemName: "arrow.up.circle.fill") }
                .buttonStyle(.plain)
                .foregroundColor(Theme.mint)
        }
        .padding(10)
        .background(Theme.panelAlt)
    }

    private func send() {
        guard let id = store.selectedTaskId, !text.isEmpty else { return }
        store.sendIntervention(taskId: id, text: text)
        text = ""
    }
}
