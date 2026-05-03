// SessionsPane: history of dispatched tasks. Filters the existing tasks
// list by status (completed / failed / cancelled). Click a row to jump back
// to its detail in the Tasks pane.

import SwiftUI
import LivingMacCore

struct SessionsPane: View {
    @EnvironmentObject var store: AppStore

    enum StatusFilter: String, CaseIterable, Identifiable {
        case all, done, failed, cancelled
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
    }

    @State private var filter: StatusFilter = .all

    private var sessions: [LivingTask] {
        let finished = store.tasks.filter { task in
            switch task.status {
            case .done, .failed, .cancelled: return true
            case .queued, .running, .spawning: return false
            }
        }
        guard filter != .all else { return finished }
        return finished.filter { task in
            switch (filter, task.status) {
            case (.done, .done), (.failed, .failed), (.cancelled, .cancelled):
                return true
            default:
                return false
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Sessions")
                    .font(.system(.title2, design: .monospaced).bold())
                    .foregroundColor(Theme.text)
                Spacer()
                ForEach(StatusFilter.allCases) { f in
                    Button(action: { filter = f }) {
                        Text(f.label)
                            .font(Theme.monoSm)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(filter == f ? Theme.mint.opacity(0.18) : Theme.panel)
                            .foregroundColor(filter == f ? Theme.mint : Theme.textDim)
                            .cornerRadius(3)
                    }
                    .buttonStyle(.plain)
                }
                Text("\(sessions.count)")
                    .font(Theme.monoSm).foregroundColor(Theme.textDim)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Divider().background(Theme.border)

            if sessions.isEmpty {
                VStack {
                    Spacer()
                    Text("no past sessions")
                        .font(Theme.monoSm).foregroundColor(Theme.textDim)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(sessions) { task in
                            SessionRow(task: task) {
                                store.selectedTaskId = task.id
                                store.selectedSection = .tasks
                            }
                        }
                    }
                }
            }
        }
        .background(Theme.bg)
    }
}

private struct SessionRow: View {
    let task: LivingTask
    let onClick: () -> Void

    private var statusColor: Color {
        switch task.status {
        case .done: return Theme.mint
        case .failed: return Theme.red
        case .cancelled: return Theme.textDim
        default: return Theme.textDim
        }
    }

    private var relative: String {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f.localizedString(for: task.updatedAt, relativeTo: Date())
    }

    var body: some View {
        Button(action: onClick) {
            HStack(spacing: 12) {
                Circle().fill(statusColor).frame(width: 8, height: 8)
                Text(String(task.id.prefix(8)))
                    .font(Theme.monoSm).foregroundColor(Theme.textDim)
                Text(task.name)
                    .lineLimit(1)
                Spacer()
                Text(task.runtime.rawValue)
                    .font(Theme.monoSm)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Theme.panelAlt)
                    .cornerRadius(3)
                Text(task.status.rawValue)
                    .font(Theme.monoSm).foregroundColor(statusColor)
                Text(relative)
                    .font(Theme.monoSm).foregroundColor(Theme.textDim)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .contentShape(Rectangle())
            .overlay(
                Rectangle().frame(height: 1).foregroundColor(Theme.border),
                alignment: .bottom
            )
        }
        .buttonStyle(.plain)
    }
}
