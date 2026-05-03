// TaskEventLogTab: structured event log for the selected task. Shows the
// local subprocess sidecar (`store.lines`) interleaved with backend events
// fetched from /api/living/tasks/{id}/events. Filter chips: All / MCP /
// Stdout / System.

import SwiftUI
import LivingMacCore

struct TaskEventLogTab: View {
    let taskId: String
    @EnvironmentObject var store: AppStore

    enum Filter: String, CaseIterable, Identifiable {
        case all, mcp, system, errors
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
    }

    @State private var filter: Filter = .all
    @State private var remoteEvents: [LivingEvent] = []
    @State private var timer: Timer?

    private var localLines: [TerminalLine] {
        store.lines[taskId] ?? []
    }

    private var rows: [EventRow] {
        var combined: [EventRow] = []
        for line in localLines {
            combined.append(EventRow(
                id: "local-\(line.id.uuidString)",
                kind: kindLabel(line.kind),
                text: line.text,
                color: color(for: line.kind),
                timestamp: line.timestamp,
                source: .local
            ))
        }
        for ev in remoteEvents {
            combined.append(EventRow(
                id: "remote-\(ev.id.uuidString)",
                kind: ev.kind.rawValue,
                text: payloadString(ev),
                color: Theme.purple,
                timestamp: ev.createdAt,
                source: .remote
            ))
        }
        let filtered = combined.filter { matches(filter: filter, row: $0) }
        return filtered.sorted { $0.timestamp < $1.timestamp }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach(Filter.allCases) { f in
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
                Spacer()
                Text("\(rows.count) events").font(Theme.monoSm).foregroundColor(Theme.textDim)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            Divider().background(Theme.border)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(rows) { row in
                            EventRowView(row: row).id(row.id)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onChange(of: rows.count) { _ in
                    if let last = rows.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
        .background(Theme.bg)
        .onAppear { startPolling() }
        .onDisappear { stopPolling() }
        .onChange(of: taskId) { _ in remoteEvents = []; pollRemote() }
    }

    private func kindLabel(_ k: TerminalLineKind) -> String { k.rawValue }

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

    private func matches(filter: Filter, row: EventRow) -> Bool {
        switch filter {
        case .all: return true
        case .mcp: return row.kind == "mcp" || row.source == .remote
        case .system: return row.kind == "system" || row.kind == "info"
        case .errors: return row.kind == "error" || row.kind == "stderr"
        }
    }

    private func payloadString(_ ev: LivingEvent) -> String {
        if ev.payload.isEmpty { return "" }
        let parts = ev.payload.map { "\($0.key)=\(payloadValue($0.value))" }
        return parts.joined(separator: " ")
    }

    private func payloadValue(_ v: AnyCodable) -> String {
        switch v.value {
        case let s as String: return s
        case let i as Int: return String(i)
        case let d as Double: return String(d)
        case let b as Bool: return String(b)
        default: return "?"
        }
    }

    private func startPolling() {
        pollRemote()
        timer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { _ in pollRemote() }
    }

    private func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    private func pollRemote() {
        let id = taskId
        Task { @MainActor in
            if let events = try? await store.fetchTaskEvents(taskId: id) {
                remoteEvents = events
            }
        }
    }
}

struct EventRow: Identifiable {
    enum Source { case local, remote }
    let id: String
    let kind: String
    let text: String
    let color: Color
    let timestamp: Date
    let source: Source
}

private struct EventRowView: View {
    let row: EventRow

    private static let timeFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(Self.timeFmt.string(from: row.timestamp))
                .font(Theme.monoSm).foregroundColor(Theme.textDim)
                .frame(width: 64, alignment: .leading)
            Text(row.kind)
                .font(Theme.monoSm).foregroundColor(row.color)
                .frame(width: 70, alignment: .leading)
            Text(row.text)
                .font(Theme.mono)
                .foregroundColor(row.color == Theme.textDim ? Theme.textDim : Theme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 12).padding(.vertical, 2)
    }
}
