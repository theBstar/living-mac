// AddProjectModal: three-mode "register a new git repo with Living" sheet.
//
// Modes:
// * Pick existing — NSOpenPanel for an on-disk folder; validates `.git` exists,
//   optional `git init` for empty dirs.
// * Clone from URL — `git clone <url> <parent>/<name>`, progress streamed.
// * Create new — `git init <parent>/<name>` + initial commit.
//
// All three end in `store.addProject(...)` and dismiss.

import SwiftUI
import AppKit
import LivingMacCore

struct AddProjectModal: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    enum Mode: String, CaseIterable, Identifiable {
        case pick, clone, create
        var id: String { rawValue }
        var label: String {
            switch self {
            case .pick: return "Pick existing"
            case .clone: return "Clone"
            case .create: return "Create new"
            }
        }
    }

    @State private var mode: Mode = .pick

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Circle().fill(Theme.mint).frame(width: 10, height: 10)
                Text("Add project")
                    .font(.system(.title2, design: .monospaced).bold())
                    .foregroundColor(Theme.text)
                Spacer()
                Button("close") { dismiss() }
                    .buttonStyle(.plain)
                    .foregroundColor(Theme.textDim)
            }

            Picker("", selection: $mode) {
                ForEach(Mode.allCases) { m in
                    Text(m.label).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch mode {
            case .pick:   PickExistingForm(onDone: dismiss.callAsFunction)
            case .clone:  CloneForm(onDone: dismiss.callAsFunction)
            case .create: CreateForm(onDone: dismiss.callAsFunction)
            }

            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(width: 600, height: 460)
        .background(Theme.bg)
        .foregroundColor(Theme.text)
        .font(Theme.mono)
    }
}

// MARK: - Pick existing

private struct PickExistingForm: View {
    @EnvironmentObject var store: AppStore
    let onDone: () -> Void

    @State private var path: URL?
    @State private var initIfMissing: Bool = false
    @State private var name: String = ""
    @State private var error: String?
    @State private var working: Bool = false

    private var hasDotGit: Bool {
        guard let p = path else { return false }
        return FileManager.default.fileExists(atPath: p.appendingPathComponent(".git").path)
    }

    private var canAdd: Bool {
        guard !working, let _ = path else { return false }
        return hasDotGit || initIfMissing
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Pick a git repo on disk. Living will create per-task worktrees inside ~/.living/worktrees/<projectId>/.")
                .font(Theme.monoSm).foregroundColor(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Text(path?.path ?? "(no folder)")
                    .lineLimit(1).truncationMode(.middle)
                    .foregroundColor(path == nil ? Theme.textDim : Theme.text)
                Spacer()
                Button("choose folder…") { pick() }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Theme.panelAlt).cornerRadius(4)
            }

            if let _ = path, !hasDotGit {
                Toggle(isOn: $initIfMissing) {
                    Text("No .git here. Initialize as a git repo (`git init`).")
                        .font(Theme.monoSm).foregroundColor(Theme.text)
                }
                .toggleStyle(.checkbox)
            }

            HStack {
                Text("name").foregroundColor(Theme.textDim).frame(width: 60, alignment: .leading)
                TextField("project name", text: $name).textFieldStyle(.plain).padding(6).background(Theme.panel)
            }

            if let err = error {
                Text(err).foregroundColor(Theme.red).font(Theme.monoSm)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button(action: { Task { await add() } }) {
                    HStack(spacing: 6) {
                        if working { ProgressView().controlSize(.small) }
                        Text(working ? "adding…" : "add")
                    }
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(canAdd ? Theme.mint.opacity(0.18) : Theme.panel)
                    .foregroundColor(canAdd ? Theme.mint : Theme.textDim)
                    .cornerRadius(4)
                }
                .buttonStyle(.plain)
                .disabled(!canAdd)
            }
        }
    }

    private func pick() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.allowsMultipleSelection = false
        p.prompt = "Pick"
        if p.runModal() == .OK, let url = p.url {
            path = url
            if name.isEmpty { name = url.lastPathComponent }
            initIfMissing = false
            error = nil
        }
    }

    private func add() async {
        guard let url = path else { return }
        error = nil
        working = true
        defer { working = false }

        if !hasDotGit && initIfMissing {
            // Confirm dialog before destructive `git init`.
            let alert = NSAlert()
            alert.messageText = "Initialize git in this folder?"
            alert.informativeText = "Living will run `git init` in:\n\(url.path)\n\nThis is safe but will create a new repository in the chosen folder."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Init and add")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() != .alertFirstButtonReturn { return }
            do {
                try await runGit(["init"], cwd: url)
                try await runGit(["add", "."], cwd: url)
                _ = try? await runGit(["commit", "-m", "Initial commit", "--allow-empty"], cwd: url)
            } catch {
                self.error = "git init failed: \(error)"
                return
            }
        }

        let branch = (try? await detectDefaultBranch(at: url)) ?? "main"
        let project = Project(
            name: name.isEmpty ? url.lastPathComponent : name,
            path: url,
            defaultBranch: branch
        )
        do {
            try await store.addProject(project)
            onDone()
        } catch {
            self.error = "failed to register: \(error.localizedDescription)"
        }
    }
}

// MARK: - Clone

private struct CloneForm: View {
    @EnvironmentObject var store: AppStore
    let onDone: () -> Void

    @State private var url: String = ""
    @State private var parent: URL?
    @State private var name: String = ""
    @State private var working: Bool = false
    @State private var log: String = ""
    @State private var error: String?

    private var derivedName: String {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let last = trimmed.split(separator: "/").last.map(String.init) ?? ""
        return last.hasSuffix(".git") ? String(last.dropLast(4)) : last
    }

    private var canClone: Bool {
        !working && !url.isEmpty && parent != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Clone a git repo. Living will register the cloned folder as a project.")
                .font(Theme.monoSm).foregroundColor(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Text("git url").foregroundColor(Theme.textDim).frame(width: 80, alignment: .leading)
                TextField("https://github.com/owner/repo.git", text: $url)
                    .textFieldStyle(.plain).padding(6).background(Theme.panel)
                    .onChange(of: url) { _ in if name.isEmpty { name = derivedName } }
            }
            HStack {
                Text("parent").foregroundColor(Theme.textDim).frame(width: 80, alignment: .leading)
                Text(parent?.path ?? "(no folder)")
                    .lineLimit(1).truncationMode(.middle)
                    .foregroundColor(parent == nil ? Theme.textDim : Theme.text)
                Spacer()
                Button("choose…") { pickParent() }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Theme.panelAlt).cornerRadius(4)
            }
            HStack {
                Text("name").foregroundColor(Theme.textDim).frame(width: 80, alignment: .leading)
                TextField(derivedName.isEmpty ? "repo name" : derivedName, text: $name)
                    .textFieldStyle(.plain).padding(6).background(Theme.panel)
            }

            if let err = error {
                Text(err).foregroundColor(Theme.red).font(Theme.monoSm)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !log.isEmpty {
                ScrollView {
                    Text(log).font(Theme.monoSm).foregroundColor(Theme.textDim)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: 140)
                .padding(8)
                .background(Theme.panel).cornerRadius(4)
            }

            HStack {
                Spacer()
                Button(action: { Task { await clone() } }) {
                    HStack(spacing: 6) {
                        if working { ProgressView().controlSize(.small) }
                        Text(working ? "cloning…" : "clone & add")
                    }
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(canClone ? Theme.mint.opacity(0.18) : Theme.panel)
                    .foregroundColor(canClone ? Theme.mint : Theme.textDim)
                    .cornerRadius(4)
                }
                .buttonStyle(.plain)
                .disabled(!canClone)
            }
        }
    }

    private func pickParent() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.prompt = "Pick parent"
        if p.runModal() == .OK, let url = p.url {
            parent = url
        }
    }

    private func clone() async {
        guard let parentURL = parent else { return }
        let trimmedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = name.isEmpty ? derivedName : name
        guard !finalName.isEmpty else {
            error = "couldn't infer a folder name; type one"
            return
        }
        let target = parentURL.appendingPathComponent(finalName)
        if FileManager.default.fileExists(atPath: target.path) {
            error = "destination already exists: \(target.path)"
            return
        }
        working = true
        log = ""
        error = nil
        defer { working = false }

        do {
            try await runGitStreaming(
                ["clone", "--progress", trimmedURL, target.path],
                cwd: parentURL
            ) { chunk in
                Task { @MainActor in self.log.append(chunk) }
            }
        } catch {
            self.error = "git clone failed: \(error)"
            return
        }
        let branch = (try? await detectDefaultBranch(at: target)) ?? "main"
        let project = Project(name: finalName, path: target, defaultBranch: branch)
        do {
            try await store.addProject(project)
            onDone()
        } catch {
            self.error = "failed to register: \(error.localizedDescription)"
        }
    }
}

// MARK: - Create new

private struct CreateForm: View {
    @EnvironmentObject var store: AppStore
    let onDone: () -> Void

    @State private var name: String = ""
    @State private var parent: URL?
    @State private var working: Bool = false
    @State private var error: String?

    private var canCreate: Bool {
        !working && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && parent != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Create a new git repo. Living will run `git init` and an initial commit, then register it.")
                .font(Theme.monoSm).foregroundColor(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Text("name").foregroundColor(Theme.textDim).frame(width: 80, alignment: .leading)
                TextField("my-project", text: $name)
                    .textFieldStyle(.plain).padding(6).background(Theme.panel)
            }
            HStack {
                Text("parent").foregroundColor(Theme.textDim).frame(width: 80, alignment: .leading)
                Text(parent?.path ?? "(no folder)")
                    .lineLimit(1).truncationMode(.middle)
                    .foregroundColor(parent == nil ? Theme.textDim : Theme.text)
                Spacer()
                Button("choose…") { pickParent() }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Theme.panelAlt).cornerRadius(4)
            }

            if let err = error {
                Text(err).foregroundColor(Theme.red).font(Theme.monoSm)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button(action: { Task { await create() } }) {
                    HStack(spacing: 6) {
                        if working { ProgressView().controlSize(.small) }
                        Text(working ? "creating…" : "create & add")
                    }
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(canCreate ? Theme.mint.opacity(0.18) : Theme.panel)
                    .foregroundColor(canCreate ? Theme.mint : Theme.textDim)
                    .cornerRadius(4)
                }
                .buttonStyle(.plain)
                .disabled(!canCreate)
            }
        }
    }

    private func pickParent() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.prompt = "Pick parent"
        if p.runModal() == .OK, let url = p.url {
            parent = url
        }
    }

    private func create() async {
        guard let parentURL = parent else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = parentURL.appendingPathComponent(trimmed)
        if FileManager.default.fileExists(atPath: target.path) {
            error = "destination already exists: \(target.path)"
            return
        }
        working = true
        error = nil
        defer { working = false }

        do {
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            let readme = target.appendingPathComponent("README.md")
            try "# \(trimmed)\n".data(using: .utf8)?.write(to: readme)
            try await runGit(["init"], cwd: target)
            try await runGit(["add", "."], cwd: target)
            try await runGit(["commit", "-m", "Initial commit"], cwd: target)
        } catch {
            self.error = "git init failed: \(error)"
            return
        }
        let branch = (try? await detectDefaultBranch(at: target)) ?? "main"
        let project = Project(name: trimmed, path: target, defaultBranch: branch)
        do {
            try await store.addProject(project)
            onDone()
        } catch {
            self.error = "failed to register: \(error.localizedDescription)"
        }
    }
}

// MARK: - Helpers

private func runGit(_ args: [String], cwd: URL) async throws {
    try await Task.detached {
        let runner = SystemGitRunner()
        _ = try runner.run(args, cwd: cwd.path)
    }.value
}

/// Streams git stdout+stderr into the callback as it arrives.
private func runGitStreaming(_ args: [String], cwd: URL, onChunk: @escaping (String) -> Void) async throws {
    try await Task.detached {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["git"] + args
        process.currentDirectoryURL = cwd
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let handle = pipe.fileHandleForReading
        handle.readabilityHandler = { fh in
            let data = fh.availableData
            if data.isEmpty { return }
            if let s = String(data: data, encoding: .utf8) { onChunk(s) }
        }
        try process.run()
        process.waitUntilExit()
        handle.readabilityHandler = nil
        if process.terminationStatus != 0 {
            throw GitError(exitCode: process.terminationStatus, stderr: "exit code \(process.terminationStatus)")
        }
    }.value
}

/// Returns the name (e.g. "main") of the default branch as reported by
/// `git symbolic-ref refs/remotes/origin/HEAD`. Falls back to current HEAD.
private func detectDefaultBranch(at url: URL) async throws -> String {
    let runner = SystemGitRunner()
    if let out = try? runner.run(["symbolic-ref", "refs/remotes/origin/HEAD"], cwd: url.path) {
        // e.g. "refs/remotes/origin/main\n" -> "main"
        let trimmed = out.trimmingCharacters(in: .whitespacesAndNewlines)
        if let last = trimmed.split(separator: "/").last { return String(last) }
    }
    if let out = try? runner.run(["symbolic-ref", "--short", "HEAD"], cwd: url.path) {
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    return "main"
}
