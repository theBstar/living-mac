// TaskFilesTab: shows `git status --porcelain` for the task's worktree.
// Polls every 2s while visible. Click a row → opens parent dir in Finder.

import SwiftUI
import AppKit
import LivingMacCore

struct TaskFilesTab: View {
    let taskId: String
    @EnvironmentObject var store: AppStore
    @State private var entries: [PorcelainEntry] = []
    @State private var error: String?
    @State private var lastFetched: Date?
    @State private var timer: Timer?

    private var cwd: URL? { store.taskCwds[taskId] }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("\(entries.count) changed")
                    .font(Theme.monoSm).foregroundColor(Theme.textDim)
                Spacer()
                if let t = lastFetched {
                    Text("updated \(t, format: .relative(presentation: .numeric))")
                        .font(Theme.monoSm).foregroundColor(Theme.textDim)
                }
                Button(action: refresh) {
                    Image(systemName: "arrow.clockwise").font(Theme.monoSm)
                }
                .buttonStyle(.plain)
                .foregroundColor(Theme.textDim)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            Divider().background(Theme.border)

            if let err = error {
                Spacer()
                Text(err).foregroundColor(Theme.red).font(Theme.monoSm)
                Spacer()
            } else if entries.isEmpty {
                Spacer()
                Text("no changes")
                    .font(Theme.monoSm).foregroundColor(Theme.textDim)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(entries) { e in
                            PorcelainRow(entry: e, cwd: cwd)
                        }
                    }
                }
            }
        }
        .background(Theme.bg)
        .onAppear { startPolling() }
        .onDisappear { stopPolling() }
        .onChange(of: taskId) { _ in entries = []; error = nil; refresh() }
    }

    private func startPolling() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { _ in refresh() }
    }

    private func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    private func refresh() {
        guard let cwd = cwd else {
            error = "no worktree for this task"
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let runner = SystemGitRunner()
                let out = try runner.run(["status", "--porcelain"], cwd: cwd.path)
                let parsed = PorcelainEntry.parse(out)
                DispatchQueue.main.async {
                    entries = parsed
                    error = nil
                    lastFetched = Date()
                }
            } catch let err as GitError {
                DispatchQueue.main.async {
                    error = "git status failed: \(err.stderr)"
                }
            } catch {
                DispatchQueue.main.async {
                    self.error = error.localizedDescription
                }
            }
        }
    }
}

struct PorcelainEntry: Identifiable {
    let id: String
    let xy: String  // 2-char status
    let path: String

    static func parse(_ out: String) -> [PorcelainEntry] {
        out.split(separator: "\n").compactMap { raw in
            guard raw.count >= 3 else { return nil }
            let xy = String(raw.prefix(2))
            let path = String(raw.dropFirst(3))
            return PorcelainEntry(id: path, xy: xy, path: path)
        }
    }

    var humanStatus: String {
        switch xy.trimmingCharacters(in: .whitespaces) {
        case "M": return "modified"
        case "A": return "added"
        case "D": return "deleted"
        case "R": return "renamed"
        case "C": return "copied"
        case "U": return "conflict"
        case "??": return "untracked"
        case "MM": return "modified, mod-staged"
        case "AM": return "added, modified"
        default: return xy
        }
    }

    var statusColor: Color {
        let leading = xy.trimmingCharacters(in: .whitespaces)
        switch leading {
        case "M", "MM", "AM": return Theme.blue
        case "A": return Theme.mint
        case "D": return Theme.red
        case "??": return Theme.textDim
        case "U", "UU": return Theme.red
        default: return Theme.textDim
        }
    }
}

private struct PorcelainRow: View {
    let entry: PorcelainEntry
    let cwd: URL?

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                Text(entry.xy)
                    .font(Theme.monoSm)
                    .foregroundColor(entry.statusColor)
                    .frame(width: 28, alignment: .leading)
                Text(entry.path)
                    .font(Theme.mono)
                    .lineLimit(1)
                Spacer()
                Text(entry.humanStatus)
                    .font(Theme.monoSm)
                    .foregroundColor(Theme.textDim)
            }
            .padding(.horizontal, 12).padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Reveal in Finder")
    }

    private func open() {
        guard let cwd = cwd else { return }
        let url = cwd.appendingPathComponent(entry.path)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
