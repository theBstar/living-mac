// TaskDiffTab: renders `git diff <baseBranch>...HEAD` for the task's worktree
// with simple per-line coloring. Polls every 5s.

import SwiftUI
import LivingMacCore

struct TaskDiffTab: View {
    let taskId: String
    @EnvironmentObject var store: AppStore
    @State private var diff: String = ""
    @State private var error: String?
    @State private var lastFetched: Date?
    @State private var timer: Timer?

    private var cwd: URL? { store.taskCwds[taskId] }
    private var baseBranch: String? {
        if let wt = store.taskWorktrees[taskId],
           let project = store.projects.first(where: { $0.id == wt.projectId }) {
            return project.defaultBranch
        }
        return store.currentProject?.defaultBranch
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if let base = baseBranch {
                    Text("vs \(base)")
                        .font(Theme.monoSm).foregroundColor(Theme.textDim)
                }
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
            } else if diff.isEmpty {
                Spacer()
                Text("no diff yet")
                    .font(Theme.monoSm).foregroundColor(Theme.textDim)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(diff.split(separator: "\n", omittingEmptySubsequences: false).enumerated()),
                                id: \.offset) { _, line in
                            Text(String(line))
                                .font(Theme.mono)
                                .foregroundColor(color(for: line))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 12)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .background(Theme.bg)
        .onAppear { startPolling() }
        .onDisappear { stopPolling() }
        .onChange(of: taskId) { _ in diff = ""; error = nil; refresh() }
    }

    private func startPolling() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { _ in refresh() }
    }

    private func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    private func refresh() {
        guard let cwd = cwd, let base = baseBranch else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let runner = SystemGitRunner()
            let result = TaskDiffTab.runDiff(runner: runner, cwd: cwd, base: base)
            DispatchQueue.main.async {
                switch result {
                case .ok(let out):
                    diff = out
                    error = nil
                    lastFetched = Date()
                case .err(let msg):
                    error = msg
                }
            }
        }
    }

    private enum DiffResult { case ok(String); case err(String) }

    private static func runDiff(runner: SystemGitRunner, cwd: URL, base: String) -> DiffResult {
        do {
            let out = try runner.run(["diff", "\(base)...HEAD"], cwd: cwd.path)
            return .ok(out)
        } catch let err as GitError {
            // Common case: base branch unknown on this worktree (e.g. fresh
            // clone without remote). Fall back to working-tree diff.
            if err.stderr.contains("unknown revision") {
                if let out = try? runner.run(["diff"], cwd: cwd.path) {
                    return .ok(out)
                }
            }
            return .err("git diff failed: \(err.stderr)")
        } catch {
            return .err(error.localizedDescription)
        }
    }

    private func color(for line: Substring) -> Color {
        if line.hasPrefix("+++") || line.hasPrefix("---") { return Theme.textDim }
        if line.hasPrefix("@@") { return Theme.purple }
        if line.hasPrefix("+") { return Theme.mint }
        if line.hasPrefix("-") { return Theme.red }
        if line.hasPrefix("diff --git") { return Theme.blue }
        return Theme.text
    }
}
