// EventLogPane: org-wide event log. Aggregates the local subprocess sidecar
// (`store.lines`) across every active task and orders by timestamp. A
// per-task event log lives inside the right pane (TaskEventLogTab); this
// view is the "what's happening across all my tasks" surface.

import SwiftUI
import LivingMacCore

fileprivate struct EventLogRowData: Identifiable {
    let id: String
    let taskId: String
    let taskName: String
    let kind: TerminalLineKind
    let text: String
    let timestamp: Date
}

struct EventLogPane: View {
    @EnvironmentObject var store: AppStore
    @State private var taskFilter: String? = nil

    fileprivate typealias Row = EventLogRowData

    private var rows: [Row] {
        var out: [Row] = []
        for task in store.tasks {
            for line in store.lines[task.id] ?? [] {
                if let f = taskFilter, f != task.id { continue }
                out.append(Row(
                    id: "\(task.id)-\(line.id.uuidString)",
                    taskId: task.id,
                    taskName: task.name,
                    kind: line.kind,
                    text: line.text,
                    timestamp: line.timestamp
                ))
            }
        }
        return out.sorted { $0.timestamp > $1.timestamp }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Event log")
                    .font(.system(.title2, design: .monospaced).bold())
                    .foregroundColor(Theme.text)
                Spacer()
                Menu {
                    Button("All tasks") { taskFilter = nil }
                    Divider()
                    ForEach(store.tasks) { t in
                        Button(t.name) { taskFilter = t.id }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .font(Theme.monoSm)
                        Text(taskFilter == nil ? "all tasks" :
                             (store.tasks.first { $0.id == taskFilter }?.name ?? taskFilter!))
                            .font(Theme.monoSm)
                    }
                    .foregroundColor(Theme.textDim)
                }
                .menuStyle(.borderlessButton)
                Text("\(rows.count) events").font(Theme.monoSm).foregroundColor(Theme.textDim)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Divider().background(Theme.border)

            if rows.isEmpty {
                VStack {
                    Spacer()
                    Text("no events yet")
                        .font(Theme.monoSm).foregroundColor(Theme.textDim)
                    Text("dispatch a task to populate this log")
                        .font(Theme.monoSm).foregroundColor(Theme.textDim)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(rows) { r in
                            EventLogRow(row: r) {
                                store.selectedTaskId = r.taskId
                                store.selectedSection = .tasks
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .background(Theme.bg)
    }
}

private struct EventLogRow: View {
    let row: EventLogRowData
    let onTaskClick: () -> Void

    private static let timeFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private var color: Color {
        switch row.kind {
        case .stdout: return Theme.text
        case .stderr, .error: return Theme.red
        case .info: return Theme.blue
        case .ok: return Theme.mint
        case .mcp: return Theme.purple
        case .system: return Theme.textDim
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(Self.timeFmt.string(from: row.timestamp))
                .font(Theme.monoSm).foregroundColor(Theme.textDim)
                .frame(width: 64, alignment: .leading)
            Button(action: onTaskClick) {
                Text(row.taskName)
                    .font(Theme.monoSm)
                    .foregroundColor(Theme.blue)
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
            .frame(width: 140, alignment: .leading)
            Text(row.kind.rawValue)
                .font(Theme.monoSm)
                .foregroundColor(color)
                .frame(width: 60, alignment: .leading)
            Text(row.text)
                .font(Theme.mono)
                .foregroundColor(color == Theme.textDim ? Theme.textDim : Theme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 12).padding(.vertical, 2)
    }
}
