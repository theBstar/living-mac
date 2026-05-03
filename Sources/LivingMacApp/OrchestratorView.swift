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
                .frame(width: 220)
                .background(Theme.panel)

            Divider().background(Theme.border)

            MiddlePane()
                .frame(maxWidth: .infinity)
                .background(Theme.bg)

            Divider().background(Theme.border)

            if store.rightPaneCollapsed {
                CollapsedWorktreeStrip()
                    .frame(width: 32)
                    .background(Theme.panel)
                    .transition(.move(edge: .trailing))
            } else {
                WorktreePane()
                    .frame(width: 520)
                    .background(Theme.panel)
                    .transition(.move(edge: .trailing))
            }
        }
        .background(Theme.bg)
        .foregroundColor(Theme.text)
        .font(Theme.mono)
        .sheet(isPresented: $store.loginPrompt) { LoginPromptView() }
        .sheet(isPresented: $store.showOnboarding) { OnboardingView() }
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
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 8) {
                Circle().fill(Theme.mint).frame(width: 10, height: 10)
                Text("living").font(.system(.body, design: .monospaced).bold())
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)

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
