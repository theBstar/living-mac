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
            ConnectionsPane()
        case .eventLog:
            EventLogPane()
        case .sessions:
            SessionsPane()
        case .settings:
            SettingsPane()
        }
    }
}
