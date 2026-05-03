// First-launch onboarding sheet. Two steps:
// 1. Connect your agents — install/locate claude-code, codex
// 2. Add your first project — register a git repo as Living's dispatch base
//
// Re-openable from the Task menu. Repeat users with all runtimes installed
// AND at least one project see nothing on launch.

import SwiftUI
import LivingMacCore

struct OnboardingView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Circle().fill(Theme.mint).frame(width: 10, height: 10)
                    Text("Set up Living")
                        .font(.system(.title2, design: .monospaced).bold())
                        .foregroundColor(Theme.text)
                }
                Text("Two quick steps: point Living at your agent CLIs, then add a git repo to dispatch tasks against.")
                    .font(Theme.monoSm)
                    .foregroundColor(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Step 1 — runtimes
            VStack(alignment: .leading, spacing: 8) {
                StepHeader(index: 1, title: "Connect your agents",
                           done: !RuntimeDetector.supportedRuntimes.contains { (store.runtimes[$0]?.path) == nil })
                ForEach(AgentRuntime.allCases, id: \.self) { runtime in
                    RuntimeRow(info: store.runtimes[runtime]
                                ?? RuntimeInfo(runtime: runtime, path: nil, version: nil,
                                               installHint: RuntimeDetector.installHint(for: runtime)))
                }
                Button(action: { store.reScanRuntimes() }) {
                    Label("re-scan", systemImage: "arrow.clockwise")
                        .font(Theme.monoSm)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Theme.panel)
                        .foregroundColor(Theme.text)
                        .cornerRadius(4)
                }
                .buttonStyle(.plain)
            }

            Divider().background(Theme.border)

            // Step 2 — project
            VStack(alignment: .leading, spacing: 8) {
                StepHeader(index: 2, title: "Add your first project",
                           done: !store.projects.isEmpty)
                if store.projects.isEmpty {
                    HStack {
                        Text("Living dispatches every task into a git worktree of a project you choose.")
                            .font(Theme.monoSm).foregroundColor(Theme.textDim)
                        Spacer()
                        Button(action: { store.showAddProject = true }) {
                            Text("Add Project")
                                .font(Theme.monoSm)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Theme.mint.opacity(0.18))
                                .foregroundColor(Theme.mint)
                                .cornerRadius(4)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(12)
                    .background(Theme.panel)
                    .cornerRadius(6)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.border, lineWidth: 1))
                } else {
                    ForEach(store.projects) { p in
                        HStack {
                            Image(systemName: "folder").foregroundColor(Theme.mint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name).foregroundColor(Theme.text)
                                Text(p.path.path)
                                    .font(Theme.monoSm).foregroundColor(Theme.textDim)
                                    .lineLimit(1).truncationMode(.middle)
                            }
                            Spacer()
                            if store.currentProjectId == p.id {
                                Text("active").font(Theme.monoSm).foregroundColor(Theme.mint)
                            }
                        }
                        .padding(8)
                        .background(Theme.panel)
                        .cornerRadius(4)
                    }
                    Button(action: { store.showAddProject = true }) {
                        Label("Add another", systemImage: "plus")
                            .font(Theme.monoSm)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Theme.panel)
                            .foregroundColor(Theme.text)
                            .cornerRadius(4)
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack {
                Spacer()
                Button(action: { store.dismissOnboarding() }) {
                    Text("continue")
                        .font(Theme.monoSm)
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background(Theme.mint.opacity(0.18))
                        .foregroundColor(Theme.mint)
                        .cornerRadius(4)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 580)
        .background(Theme.bg)
        .foregroundColor(Theme.text)
        .font(Theme.mono)
    }
}

private struct StepHeader: View {
    let index: Int
    let title: String
    let done: Bool

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(done ? Theme.mint.opacity(0.22) : Theme.panelAlt)
                    .frame(width: 22, height: 22)
                if done {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Theme.mint)
                } else {
                    Text("\(index)")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(Theme.text)
                }
            }
            Text(title)
                .font(.system(.body, design: .monospaced).bold())
                .foregroundColor(Theme.text)
            Spacer()
        }
    }
}

private struct RuntimeRow: View {
    let info: RuntimeInfo

    private var dotColor: Color {
        if info.installHint == "Coming soon" { return Theme.textDim }
        return info.isInstalled ? Theme.mint : Theme.red
    }

    private var statusLabel: String {
        if info.installHint == "Coming soon" { return "coming soon" }
        return info.isInstalled ? "ready" : "not installed"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Circle().fill(dotColor).frame(width: 8, height: 8)
                Text(info.runtime.displayName)
                    .font(.system(.body, design: .monospaced).bold())
                    .foregroundColor(Theme.text)
                Spacer()
                Text(statusLabel)
                    .font(Theme.monoSm)
                    .foregroundColor(dotColor)
            }
            if let path = info.path {
                Text(path + (info.version.map { " · \($0)" } ?? ""))
                    .font(Theme.monoSm)
                    .foregroundColor(Theme.textDim)
                    .lineLimit(2)
                    .textSelection(.enabled)
            } else if info.installHint == "Coming soon" {
                Text("Native Cursor CLI support is on the roadmap.")
                    .font(Theme.monoSm)
                    .foregroundColor(Theme.textDim)
            } else {
                HStack(spacing: 4) {
                    Text("install:")
                        .font(Theme.monoSm)
                        .foregroundColor(Theme.textDim)
                    if let url = URL(string: info.installHint) {
                        Link(info.installHint, destination: url)
                            .font(Theme.monoSm)
                            .foregroundColor(Theme.blue)
                    } else {
                        Text(info.installHint)
                            .font(Theme.monoSm)
                            .foregroundColor(Theme.blue)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel)
        .cornerRadius(6)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.border, lineWidth: 1))
    }
}
