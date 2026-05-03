// TaskShipTab: per-task "Ship" pane. Two modes (PR via gh / local merge),
// emdash-style status pills, three merge strategies. Drives the
// MergeService methods on AppStore and surfaces backend state from
// AppStore.taskPullRequests.

import SwiftUI
import LivingMacCore
#if canImport(AppKit)
import AppKit
#endif

struct TaskShipTab: View {
    let taskId: String
    @EnvironmentObject var store: AppStore

    @State private var mode: MergeMode = .pullRequest
    @State private var baseBranch: String = "main"
    @State private var title: String = ""
    @State private var bodyText: String = ""
    @State private var draft: Bool = false
    @State private var strategy: LivingMergeStrategy = .squash
    @State private var inFlight: Bool = false
    @State private var errorMessage: String?
    @State private var dirtyHostBranch: Bool = false
    @State private var didInit: Bool = false

    private var worktree: Worktree? { store.taskWorktrees[taskId] }
    private var pr: LivingPullRequest? { store.taskPullRequests[taskId] }
    private var task: LivingTask? { store.tasks.first { $0.id == taskId } }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().background(Theme.border)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let err = errorMessage {
                        errorBanner(err)
                    }
                    ghAuthBannerIfNeeded
                    modeToggle
                    if mode == .pullRequest {
                        prModePanel
                    } else {
                        localModePanel
                    }
                    diffPreview
                }
                .padding(16)
            }
        }
        .background(Theme.bg)
        .onAppear { initIfNeeded() }
        .onChange(of: taskId) { _ in didInit = false; initIfNeeded() }
    }

    // MARK: - Sections

    private var header: some View {
        HStack {
            Text("Ship")
                .font(.system(.headline, design: .monospaced))
                .foregroundColor(Theme.text)
            Spacer()
            if let wt = worktree {
                Image(systemName: "arrow.triangle.branch")
                    .font(Theme.monoSm).foregroundColor(Theme.textDim)
                Text(wt.branch)
                    .font(Theme.monoSm).foregroundColor(Theme.textDim)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }

    private func errorBanner(_ msg: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(Theme.red)
            Text(msg)
                .font(Theme.monoSm)
                .foregroundColor(Theme.red)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("dismiss") { errorMessage = nil }
                .buttonStyle(.plain)
                .font(Theme.monoSm)
                .foregroundColor(Theme.textDim)
        }
        .padding(10)
        .background(Theme.red.opacity(0.08))
        .cornerRadius(4)
    }

    @ViewBuilder
    private var ghAuthBannerIfNeeded: some View {
        if mode == .pullRequest, store.ghAuth == .needsLogin {
            HStack(spacing: 10) {
                Image(systemName: "key.fill").foregroundColor(Color.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("gh CLI is not authenticated")
                        .font(Theme.monoSm).foregroundColor(Theme.text)
                    Text("Run this in a terminal, then click Refresh:")
                        .font(Theme.monoSm).foregroundColor(Theme.textDim)
                    Text("gh auth login")
                        .font(Theme.mono).foregroundColor(Theme.mint)
                }
                Spacer()
                Button("copy") {
                    #if canImport(AppKit)
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("gh auth login", forType: .string)
                    #endif
                }
                .buttonStyle(.plain).font(Theme.monoSm).foregroundColor(Theme.textDim)
                Button("refresh") {
                    Task { await store.refreshGhAuth() }
                }
                .buttonStyle(.plain).font(Theme.monoSm).foregroundColor(Theme.mint)
            }
            .padding(10)
            .background(Color.orange.opacity(0.08))
            .cornerRadius(4)
        }
    }

    private var modeToggle: some View {
        Picker("Mode", selection: $mode) {
            Text("Pull Request").tag(MergeMode.pullRequest)
            Text("Local Merge").tag(MergeMode.local)
        }
        .pickerStyle(.segmented)
    }

    @ViewBuilder
    private var prModePanel: some View {
        if let pr = pr, pr.prNumber != nil {
            prStatusPanel(pr)
        } else {
            prCreateForm
        }
    }

    private var prCreateForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            row(label: "Base", trailing: AnyView(
                TextField("base branch", text: $baseBranch).textFieldStyle(.roundedBorder)
            ))
            row(label: "Title", trailing: AnyView(
                TextField("PR title", text: $title).textFieldStyle(.roundedBorder)
            ))
            VStack(alignment: .leading, spacing: 4) {
                Text("Body").font(Theme.monoSm).foregroundColor(Theme.textDim)
                TextEditor(text: $bodyText)
                    .font(Theme.mono)
                    .frame(minHeight: 100)
                    .padding(4)
                    .background(Theme.panel)
                    .cornerRadius(4)
            }
            Toggle("Open as draft", isOn: $draft)
                .toggleStyle(.checkbox)
                .font(Theme.monoSm)
            HStack {
                Spacer()
                Button(action: pushAndOpen) {
                    HStack(spacing: 6) {
                        if inFlight { ProgressView().controlSize(.small) }
                        Text(inFlight ? "Pushing…" : "Push & Open PR")
                            .font(Theme.monoSm)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Theme.mint.opacity(0.18))
                    .foregroundColor(Theme.mint)
                    .cornerRadius(4)
                }
                .buttonStyle(.plain)
                .disabled(inFlight || worktree == nil || title.isEmpty || baseBranch.isEmpty || store.ghAuth == .needsLogin)
                .opacity((inFlight || title.isEmpty || baseBranch.isEmpty) ? 0.5 : 1)
            }
        }
        .padding(14)
        .background(Theme.panel)
        .cornerRadius(6)
    }

    private func prStatusPanel(_ pr: LivingPullRequest) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                statusPill(pr)
                Spacer()
                if let urlStr = pr.prUrl, let url = URL(string: urlStr) {
                    Link("PR #\(pr.prNumber ?? 0)", destination: url)
                        .font(Theme.monoSm).foregroundColor(Theme.mint)
                }
                Button(action: { Task { await store.refreshPullRequestState(taskId: taskId) } }) {
                    Image(systemName: "arrow.clockwise").font(Theme.monoSm)
                }
                .buttonStyle(.plain).foregroundColor(Theme.textDim)
            }
            Text("Branch \(pr.branchName) → \(pr.baseBranch)")
                .font(Theme.monoSm).foregroundColor(Theme.textDim)
            Picker("Strategy", selection: $strategy) {
                Text("Squash").tag(LivingMergeStrategy.squash)
                Text("Merge commit").tag(LivingMergeStrategy.merge)
                Text("Rebase").tag(LivingMergeStrategy.rebase)
            }
            .pickerStyle(.segmented)
            HStack {
                Spacer()
                Button(action: mergePr) {
                    HStack(spacing: 6) {
                        if inFlight { ProgressView().controlSize(.small) }
                        Text(mergeButtonLabel(pr: pr))
                            .font(Theme.monoSm)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(canMerge(pr) ? Theme.mint.opacity(0.18) : Theme.panelAlt)
                    .foregroundColor(canMerge(pr) ? Theme.mint : Theme.textDim)
                    .cornerRadius(4)
                }
                .buttonStyle(.plain)
                .disabled(!canMerge(pr) || inFlight)
            }
        }
        .padding(14)
        .background(Theme.panel)
        .cornerRadius(6)
    }

    private var localModePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            row(label: "Base", trailing: AnyView(
                TextField("base branch", text: $baseBranch).textFieldStyle(.roundedBorder)
            ))
            Picker("Strategy", selection: $strategy) {
                Text("Squash").tag(LivingMergeStrategy.squash)
                Text("Merge commit").tag(LivingMergeStrategy.merge)
                // Rebase is offered in local mode too; behaves as
                // "rebase the worktree onto base, then ff-merge".
                Text("Rebase").tag(LivingMergeStrategy.rebase)
            }
            .pickerStyle(.segmented)
            if dirtyHostBranch {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(Color.orange)
                    Text("Host repo has uncommitted changes — commit or stash first")
                        .font(Theme.monoSm).foregroundColor(Color.orange)
                }
            }
            HStack {
                Spacer()
                Button(action: localMerge) {
                    HStack(spacing: 6) {
                        if inFlight { ProgressView().controlSize(.small) }
                        Text(inFlight ? "Merging…" : "Merge into \(baseBranch)")
                            .font(Theme.monoSm)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Theme.mint.opacity(0.18))
                    .foregroundColor(Theme.mint)
                    .cornerRadius(4)
                }
                .buttonStyle(.plain)
                .disabled(inFlight || worktree == nil || baseBranch.isEmpty || dirtyHostBranch)
            }
        }
        .padding(14)
        .background(Theme.panel)
        .cornerRadius(6)
    }

    private var diffPreview: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Diff vs \(baseBranch.isEmpty ? "base" : baseBranch)")
                    .font(Theme.monoSm).foregroundColor(Theme.textDim)
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            Divider().background(Theme.border)
            TaskDiffTab(taskId: taskId)
                .frame(minHeight: 280)
        }
        .background(Theme.panel)
        .cornerRadius(6)
    }

    // MARK: - Helpers

    private func row(label: String, trailing: AnyView) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(label).font(Theme.monoSm).foregroundColor(Theme.textDim)
                .frame(width: 60, alignment: .leading)
            trailing
        }
    }

    private func statusPill(_ pr: LivingPullRequest) -> some View {
        let (label, color): (String, Color) = {
            switch (pr.prState, pr.mergeStateStatus) {
            case (.merged, _): return ("Merged", Theme.purple)
            case (.closed, _): return ("Closed", Theme.textDim)
            case (.open, .clean): return ("Mergeable", Theme.mint)
            case (.open, .dirty): return ("Conflicts", Theme.red)
            case (.open, .behind): return ("Behind base", Color.orange)
            case (.open, .blocked): return ("Blocked", Color.orange)
            case (.open, .hasHooks): return ("Awaiting checks", Theme.blue)
            case (.open, .unknown): return ("Checking…", Theme.textDim)
            case (.draft, _): return ("Draft", Theme.textDim)
            case (.none, _): return ("Pending", Theme.textDim)
            }
        }()
        return Text(label)
            .font(Theme.monoSm)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.18))
            .foregroundColor(color)
            .cornerRadius(3)
    }

    private func canMerge(_ pr: LivingPullRequest) -> Bool {
        pr.prState == .open && pr.mergeStateStatus == .clean
    }

    private func mergeButtonLabel(pr: LivingPullRequest) -> String {
        if pr.prState == .merged { return "Already merged" }
        switch strategy {
        case .squash: return "Merge (Squash)"
        case .merge: return "Merge (Merge commit)"
        case .rebase: return "Merge (Rebase)"
        }
    }

    // MARK: - Actions

    private func initIfNeeded() {
        guard !didInit, let wt = worktree, let task = task else { return }
        didInit = true
        title = task.name
        bodyText = "\(task.description.isEmpty ? task.name : task.description)\n\nGenerated by Living."
        Task {
            let detected = await store.defaultBaseBranch(for: wt)
            baseBranch = detected
            await store.refreshGhAuth()
            // Local-mode pre-flight: check the host repo for a clean tree.
            dirtyHostBranch = await Task.detached(priority: .userInitiated) {
                let runner = SystemCommandRunner()
                if let r = try? runner.run("git", args: ["status", "--porcelain"], cwd: wt.repoRoot, stdin: nil) {
                    return !r.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }
                return false
            }.value
        }
    }

    private func pushAndOpen() {
        inFlight = true
        errorMessage = nil
        Task {
            defer { inFlight = false }
            do {
                try await store.pushAndOpenPullRequest(
                    taskId: taskId,
                    baseBranch: baseBranch,
                    title: title,
                    body: bodyText,
                    draft: draft
                )
            } catch {
                errorMessage = describe(error)
            }
        }
    }

    private func mergePr() {
        inFlight = true
        errorMessage = nil
        Task {
            defer { inFlight = false }
            do {
                try await store.mergePullRequest(taskId: taskId, strategy: strategy)
            } catch {
                errorMessage = describe(error)
            }
        }
    }

    private func localMerge() {
        inFlight = true
        errorMessage = nil
        Task {
            defer { inFlight = false }
            do {
                try await store.runLocalMerge(
                    taskId: taskId,
                    baseBranch: baseBranch,
                    strategy: strategy,
                    commitMessage: title.isEmpty ? "Living merge" : title
                )
            } catch {
                errorMessage = describe(error)
            }
        }
    }

    private func describe(_ error: Error) -> String {
        switch error {
        case MergeServiceError.dirtyBaseBranch(let m): return m
        case MergeServiceError.pushFailed(let m): return "git push failed: \(m)"
        case MergeServiceError.prCreateFailed(let m): return "gh pr create failed: \(m)"
        case MergeServiceError.prMergeFailed(let m): return "gh pr merge failed: \(m)"
        case MergeServiceError.localMergeFailed(let m): return "local merge failed: \(m)"
        case MergeServiceError.rebaseConflict(let m): return "rebase conflict: \(m)"
        case MergeServiceError.unknownRemote(let m): return "unrecognized origin URL: \(m)"
        default: return error.localizedDescription
        }
    }
}
