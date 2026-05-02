// Right-pane worktree view: tabs (terminal / context / files / diff) + footer
// intervention input.

import SwiftUI
import LivingMacCore

struct WorktreePane: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().background(Theme.border)
            content
            Divider().background(Theme.border)
            footer
        }
    }

    @ViewBuilder
    private var header: some View {
        HStack(spacing: 0) {
            ForEach(AppStore.RightPaneTab.allCases) { tab in
                Button(action: { store.rightPaneTab = tab }) {
                    Text(tab.label)
                        .font(Theme.monoSm)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .foregroundColor(store.rightPaneTab == tab ? Theme.mint : Theme.textDim)
                        .background(store.rightPaneTab == tab ? Theme.panelAlt : Color.clear)
                }
                .buttonStyle(.plain)
            }
            Spacer()
            Button(action: { store.rightPaneCollapsed = true }) {
                Image(systemName: "sidebar.right")
                    .foregroundColor(Theme.textDim)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 10)
        }
    }

    @ViewBuilder
    private var content: some View {
        if let id = store.selectedTaskId {
            switch store.rightPaneTab {
            case .terminal:
                TerminalView(taskId: id)
            case .context, .files, .diff:
                placeholder(store.rightPaneTab.label)
            }
        } else {
            placeholder("no task selected")
        }
    }

    @ViewBuilder
    private var footer: some View {
        InterventionInput()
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

struct TerminalView: View {
    @EnvironmentObject var store: AppStore
    let taskId: String

    var lines: [TerminalLine] { store.lines[taskId] ?? [] }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(lines) { line in
                        Text(line.text)
                            .font(Theme.mono)
                            .foregroundColor(color(for: line.kind))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(line.id)
                    }
                }
                .padding(8)
            }
            .onChange(of: lines.count) { _ in
                if let last = lines.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
        .background(Theme.bg)
    }

    private func color(for kind: TerminalLineKind) -> Color {
        switch kind {
        case .stdout: return Theme.text
        case .stderr, .error: return Theme.red
        case .info: return Theme.blue
        case .ok: return Theme.mint
        case .mcp: return Theme.purple
        case .system: return Theme.textDim
        }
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
