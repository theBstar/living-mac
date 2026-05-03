// SettingsPaneContent: shared body used by both the Cmd+, sheet
// (`SettingsView`) and the sidebar `SettingsPane`. Owns the API endpoint
// switcher, runtime path summary, default-project picker, and sign-out.

import SwiftUI
import LivingMacCore

struct SettingsPaneContent: View {
    @EnvironmentObject var store: AppStore
    @State private var draft: String = ""
    @State private var savedFlash: Bool = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                apiSection
                Divider().background(Theme.border)
                projectsSection
                Divider().background(Theme.border)
                runtimesSection
                Divider().background(Theme.border)
                accountSection
            }
            .padding(20)
        }
        .background(Theme.bg)
        .onAppear { draft = store.apiBase }
    }

    // MARK: - API endpoint

    private var apiSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("API endpoint")
            TextField("https://numen.team", text: $draft)
                .textFieldStyle(.plain)
                .font(Theme.mono)
                .padding(8)
                .background(Theme.panel)
                .cornerRadius(4)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.border, lineWidth: 1))

            HStack(spacing: 8) {
                presetButton("Cloud (numen.team)", value: AppStore.apiBaseDefault)
                presetButton("Localhost (8001)", value: AppStore.apiBaseLocalhost)
                Spacer()
                Button(action: apply) {
                    Text("Apply")
                        .font(Theme.monoSm)
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background(Theme.mint.opacity(0.18))
                        .foregroundColor(Theme.mint)
                        .cornerRadius(4)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: [.command])
            }

            HStack(spacing: 8) {
                Circle()
                    .fill(savedFlash ? Theme.mint : Theme.blue)
                    .frame(width: 8, height: 8)
                Text("currently using ")
                    .font(Theme.monoSm).foregroundColor(Theme.textDim)
                + Text(store.apiBase)
                    .font(Theme.mono).foregroundColor(Theme.text)
            }
            Text("Changes apply immediately. Already-running tasks keep the endpoint they were dispatched against.")
                .font(Theme.monoSm)
                .foregroundColor(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Projects

    private var projectsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Projects")
            if store.projects.isEmpty {
                HStack {
                    Text("No projects yet.")
                        .font(Theme.monoSm).foregroundColor(Theme.textDim)
                    Spacer()
                    Button("Add Project") { store.showAddProject = true }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Theme.mint.opacity(0.18))
                        .foregroundColor(Theme.mint)
                        .cornerRadius(4)
                }
            } else {
                ForEach(store.projects) { p in
                    HStack {
                        Image(systemName: "folder")
                            .foregroundColor(store.currentProjectId == p.id ? Theme.mint : Theme.textDim)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name).foregroundColor(Theme.text)
                            Text(p.path.path)
                                .font(Theme.monoSm).foregroundColor(Theme.textDim)
                                .lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        if store.currentProjectId == p.id {
                            Text("active").font(Theme.monoSm).foregroundColor(Theme.mint)
                        } else {
                            Button("activate") { Task { await store.selectProject(p.id) } }
                                .buttonStyle(.plain)
                                .font(Theme.monoSm)
                                .foregroundColor(Theme.blue)
                        }
                    }
                    .padding(8)
                    .background(Theme.panel).cornerRadius(4)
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
    }

    // MARK: - Runtimes

    private var runtimesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionHeader("Runtimes")
                Spacer()
                Button("Re-scan") { store.reScanRuntimes() }
                    .buttonStyle(.plain)
                    .font(Theme.monoSm)
                    .foregroundColor(Theme.textDim)
                Button("Open onboarding") { store.openOnboarding() }
                    .buttonStyle(.plain)
                    .font(Theme.monoSm)
                    .foregroundColor(Theme.blue)
            }
            ForEach(AgentRuntime.allCases, id: \.self) { rt in
                let info = store.runtimes[rt]
                HStack {
                    Circle()
                        .fill(info?.path != nil ? Theme.mint : Theme.red)
                        .frame(width: 8, height: 8)
                    Text(rt.displayName).foregroundColor(Theme.text)
                    Spacer()
                    if let path = info?.path {
                        Text(path)
                            .font(Theme.monoSm).foregroundColor(Theme.textDim)
                            .lineLimit(1).truncationMode(.middle)
                            .textSelection(.enabled)
                        if let v = info?.version {
                            Text(v).font(Theme.monoSm).foregroundColor(Theme.textDim)
                        }
                    } else {
                        Text(info?.installHint == "Coming soon" ? "coming soon" : "not installed")
                            .font(Theme.monoSm)
                            .foregroundColor(info?.installHint == "Coming soon" ? Theme.textDim : Theme.red)
                    }
                }
                .padding(8)
                .background(Theme.panel)
                .cornerRadius(4)
            }
        }
    }

    // MARK: - Account

    private var accountSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Account")
            HStack {
                Circle()
                    .fill(store.hasTokenForCurrentEnv ? Theme.mint : Theme.textDim)
                    .frame(width: 8, height: 8)
                Text(store.hasTokenForCurrentEnv ? "Signed in" : "Not signed in")
                    .foregroundColor(Theme.text)
                Spacer()
                if store.hasTokenForCurrentEnv {
                    Button("Sign out") {
                        // Re-open the login prompt; it's the simplest "log
                        // back in fresh" path. A dedicated logout would clear
                        // the per-host Keychain entry — out of scope here.
                        store.loginPrompt = true
                    }
                    .buttonStyle(.plain)
                    .font(Theme.monoSm)
                    .foregroundColor(Theme.red)
                } else {
                    Button("Sign in") { store.loginPrompt = true }
                        .buttonStyle(.plain)
                        .font(Theme.monoSm)
                        .foregroundColor(Theme.mint)
                }
            }
            .padding(8)
            .background(Theme.panel)
            .cornerRadius(4)
        }
    }

    // MARK: - Helpers

    private func sectionHeader(_ s: String) -> some View {
        Text(s)
            .font(.system(.title3, design: .monospaced).bold())
            .foregroundColor(Theme.text)
    }

    private func presetButton(_ label: String, value: String) -> some View {
        Button(action: { draft = value }) {
            Text(label)
                .font(Theme.monoSm)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Theme.panel)
                .foregroundColor(Theme.text)
                .cornerRadius(4)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func apply() {
        store.setApiBase(draft)
        savedFlash = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            savedFlash = false
        }
    }
}
