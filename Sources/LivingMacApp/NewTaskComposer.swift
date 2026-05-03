// New-task flow composer. Empty composer -> context preview ribbon ->
// dispatched. Per flow-new-task.html filmstrip.

import SwiftUI
import LivingMacCore

struct NewTaskComposer: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        // Block the composer entirely when no project is selected — Living
        // can't pick a worktree cwd without one. Surface a clear CTA instead.
        if store.currentProject == nil {
            switch store.newTaskState {
            case .closed: EmptyView()
            default: NoProjectCTA()
            }
        } else {
            switch store.newTaskState {
            case .closed:
                EmptyView()
            case .composing(let text, let runtime):
                ComposerInput(text: text, runtime: runtime)
            case .previewing(let preview, let runtime, let included):
                ContextPreviewRibbon(preview: preview, runtime: runtime, included: included)
            case .dispatching:
                HStack {
                    ProgressView().controlSize(.small)
                    Text("dispatching…").foregroundColor(Theme.textDim)
                }
                .padding(12)
            }
        }
    }
}

private struct NoProjectCTA: View {
    @EnvironmentObject var store: AppStore
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "folder.badge.plus").foregroundColor(Theme.mint)
            VStack(alignment: .leading, spacing: 2) {
                Text("Add a project to dispatch tasks")
                    .foregroundColor(Theme.text)
                Text("Living needs a git repo as the worktree base.")
                    .font(Theme.monoSm).foregroundColor(Theme.textDim)
            }
            Spacer()
            Button("Add Project") { store.showAddProject = true; store.cancelNewTask() }
                .buttonStyle(.plain)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Theme.mint.opacity(0.18))
                .foregroundColor(Theme.mint)
                .cornerRadius(4)
        }
        .padding(12)
        .background(Theme.panel)
    }
}

private struct ComposerInput: View {
    @EnvironmentObject var store: AppStore
    @State var text: String
    @State var runtime: AgentRuntime

    init(text: String, runtime: AgentRuntime) {
        self._text = State(initialValue: text)
        self._runtime = State(initialValue: runtime)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(">").foregroundColor(Theme.mint)
                TextField("describe the task…", text: $text)
                    .textFieldStyle(.plain)
                    .font(Theme.mono)
                    .onSubmit { Task { await store.previewContext(text: text, runtime: runtime) } }
                Picker("", selection: $runtime) {
                    ForEach(AgentRuntime.allCases, id: \.self) { rt in
                        Text(rt.rawValue).tag(rt)
                    }
                }
                .frame(width: 140)
                Button("cancel") { store.cancelNewTask() }
                    .buttonStyle(.plain)
                    .foregroundColor(Theme.textDim)
            }
            HStack(spacing: 6) {
                Text("⏎ preview context · esc cancel")
                    .font(Theme.monoSm)
                    .foregroundColor(Theme.textDim)
                Spacer()
                if let p = store.currentProject {
                    Text("in ")
                        .font(Theme.monoSm).foregroundColor(Theme.textDim)
                    + Text(p.name)
                        .font(Theme.monoSm).foregroundColor(Theme.mint)
                }
            }
        }
        .padding(12)
        .background(Theme.panel)
    }
}

private struct ContextPreviewRibbon: View {
    @EnvironmentObject var store: AppStore
    let preview: ContextPreview
    let runtime: AgentRuntime
    @State private var included: Set<String>

    init(preview: ContextPreview, runtime: AgentRuntime, included: Set<String>) {
        self.preview = preview
        self.runtime = runtime
        self._included = State(initialValue: included)
    }

    var totalTokens: Int {
        preview.docs.filter { included.contains($0.id) }.reduce(0) { $0 + $1.tokens }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                Text("\(included.count) docs").foregroundColor(Theme.mint)
                Text("\(totalTokens) tok").foregroundColor(Theme.textDim)
                if let cost = preview.estimatedCostUsd {
                    Text(String(format: "$%.4f", cost)).foregroundColor(Theme.textDim)
                }
                Text("→ \(runtime.rawValue)").foregroundColor(Theme.textDim)
                if let p = store.currentProject {
                    Text("in \(p.name)").foregroundColor(Theme.textDim)
                }
                Spacer()
                Button("cancel") { store.cancelNewTask() }.buttonStyle(.plain)
                Button("dispatch") {
                    Task { await store.dispatch(name: preview.task, runtime: runtime, includedDocIds: Array(included)) }
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Theme.mint).foregroundColor(.black).cornerRadius(4)
            }
            .padding(.bottom, 4)
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(preview.docs) { doc in
                        DocChip(doc: doc, included: included.contains(doc.id)) {
                            if included.contains(doc.id) {
                                included.remove(doc.id)
                            } else {
                                included.insert(doc.id)
                            }
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(Theme.panel)
    }
}

private struct DocChip: View {
    let doc: ContextDoc
    let included: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: included ? "checkmark.square.fill" : "square")
                        .foregroundColor(included ? Theme.mint : Theme.textDim)
                    Text(doc.title).lineLimit(1)
                }
                HStack(spacing: 6) {
                    Text(doc.source).font(Theme.monoSm).foregroundColor(Theme.textDim)
                    Rectangle()
                        .fill(Theme.mint)
                        .frame(width: 60 * doc.confidence, height: 3)
                    Text("\(doc.tokens)tok").font(Theme.monoSm).foregroundColor(Theme.textDim)
                }
            }
            .padding(8)
            .frame(width: 220, alignment: .leading)
            .background(Theme.panelAlt)
            .cornerRadius(4)
        }
        .buttonStyle(.plain)
    }
}
