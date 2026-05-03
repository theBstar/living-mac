// TaskDetailHeader: status pill, runtime, working directory, branch, started
// time, and quick actions ([Finder] [Terminal]) for the currently selected
// task. Sits above the WorktreePane tab bar.

import SwiftUI
import AppKit
import LivingMacCore

struct TaskDetailHeader: View {
    @EnvironmentObject var store: AppStore
    let task: LivingTask

    private var worktree: Worktree? { store.taskWorktrees[task.id] }
    private var cwd: URL? { store.taskCwds[task.id] }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                StatusPill(status: task.status)
                Text(task.name)
                    .font(.system(.body, design: .monospaced).bold())
                    .lineLimit(1)
                Text(task.runtime.rawValue)
                    .font(Theme.monoSm)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Theme.panelAlt)
                    .foregroundColor(Theme.textDim)
                    .cornerRadius(3)
                Spacer()
                Button(action: openInFinder) {
                    Label("Finder", systemImage: "folder")
                        .font(Theme.monoSm)
                }
                .buttonStyle(.plain)
                .foregroundColor(Theme.textDim)
                .disabled(cwd == nil)

                Button(action: openInTerminal) {
                    Label("Terminal.app", systemImage: "terminal")
                        .font(Theme.monoSm)
                }
                .buttonStyle(.plain)
                .foregroundColor(Theme.textDim)
                .disabled(cwd == nil)
            }
            HStack(spacing: 10) {
                if let path = cwd?.path {
                    Image(systemName: "folder").font(Theme.monoSm).foregroundColor(Theme.textDim)
                    Text(path)
                        .font(Theme.monoSm).foregroundColor(Theme.textDim)
                        .lineLimit(1).truncationMode(.middle)
                        .textSelection(.enabled)
                }
                if let branch = worktree?.branch {
                    Image(systemName: "arrow.triangle.branch").font(Theme.monoSm).foregroundColor(Theme.textDim)
                    Text(branch)
                        .font(Theme.monoSm).foregroundColor(Theme.mint)
                }
                Spacer()
                Text("started \(relativeStarted)")
                    .font(Theme.monoSm).foregroundColor(Theme.textDim)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Theme.panelAlt)
    }

    private var relativeStarted: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: task.createdAt, relativeTo: Date())
    }

    private func openInFinder() {
        guard let cwd = cwd else { return }
        NSWorkspace.shared.activateFileViewerSelecting([cwd])
    }

    private func openInTerminal() {
        guard let cwd = cwd else { return }
        // Use AppleScript via NSWorkspace.open(_:withApplicationAt:configuration:)
        // This opens the cwd in Terminal.app.
        let url = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        let cfg = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open([cwd], withApplicationAt: url, configuration: cfg, completionHandler: nil)
    }
}

private struct StatusPill: View {
    let status: TaskStatus

    private var color: Color {
        switch status {
        case .running, .spawning: return Theme.blue
        case .done: return Theme.mint
        case .failed: return Theme.red
        case .queued: return Theme.textDim
        case .cancelled: return Theme.textDim
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(status.rawValue)
                .font(Theme.monoSm)
                .foregroundColor(color)
        }
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(color.opacity(0.12))
        .cornerRadius(3)
    }
}
