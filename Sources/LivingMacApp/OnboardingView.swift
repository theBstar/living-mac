// First-launch onboarding sheet. Shows resolved CLI paths and install
// instructions for any missing runtime. Surfaced only when at least one
// supported runtime (claude, codex) is missing on first launch — repeat
// users see nothing. Re-openable from the Task menu.

import SwiftUI
import LivingMacCore

struct OnboardingView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Circle().fill(Theme.mint).frame(width: 10, height: 10)
                    Text("Connect your agents")
                        .font(.system(.title2, design: .monospaced).bold())
                        .foregroundColor(Theme.text)
                }
                Text("Living spawns your local agent CLIs inside isolated worktrees. We need an absolute path because Mac apps don't see your shell PATH.")
                    .font(Theme.monoSm)
                    .foregroundColor(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 8) {
                ForEach(AgentRuntime.allCases, id: \.self) { runtime in
                    RuntimeRow(info: store.runtimes[runtime]
                                ?? RuntimeInfo(runtime: runtime, path: nil, version: nil,
                                               installHint: RuntimeDetector.installHint(for: runtime)))
                }
            }

            HStack(spacing: 10) {
                Button(action: { store.reScanRuntimes() }) {
                    Label("re-scan", systemImage: "arrow.clockwise")
                        .font(Theme.monoSm)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Theme.panel)
                        .foregroundColor(Theme.text)
                        .cornerRadius(4)
                }
                .buttonStyle(.plain)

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
        .frame(width: 560)
        .background(Theme.bg)
        .foregroundColor(Theme.text)
        .font(Theme.mono)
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
