// MiddlePane: routes between section views based on AppStore.selectedSection.
// Keeps OrchestratorView's HStack body simple.

import SwiftUI
import LivingMacCore

struct MiddlePane: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        switch store.selectedSection {
        case .tasks:
            TaskListPane()
        case .livingPRD:
            LivingPRDPane()
        case .connections:
            ComingSoonPane(title: "Connections", hint: "Manage Notion / Google Docs / GitHub.")
        case .eventLog:
            ComingSoonPane(title: "Event log", hint: "Inspect agent events stream.")
        case .sessions:
            ComingSoonPane(title: "Sessions", hint: "Replay previous agent sessions.")
        case .settings:
            ComingSoonPane(title: "Settings", hint: "Open ⌘, for the settings sheet.")
        }
    }
}

struct ComingSoonPane: View {
    let title: String
    let hint: String

    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            Text(title)
                .font(.system(.title2, design: .monospaced).bold())
                .foregroundColor(Theme.text)
            Text(hint)
                .font(Theme.monoSm)
                .foregroundColor(Theme.textDim)
            Text("coming soon")
                .font(Theme.monoSm)
                .foregroundColor(Theme.mint)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Theme.mint.opacity(0.12))
                .cornerRadius(4)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
