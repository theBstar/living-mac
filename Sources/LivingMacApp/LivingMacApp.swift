// LivingMac entry point.
//
// SwiftUI App. Three-pane shell per variant-C-v2 mockup. Dark, terminal-
// builder aesthetic, mint accent.

import SwiftUI
import LivingMacCore

@main
struct LivingMacApp: App {
    @StateObject private var store = AppStore()

    init() {
        CrashReporter.install()
    }


    var body: some Scene {
        WindowGroup("Living") {
            OrchestratorView()
                .environmentObject(store)
                .frame(minWidth: 1100, minHeight: 700)
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    store.handleURL(url)
                }
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandMenu("Task") {
                Button("New Task") { store.startNewTask() }
                    .keyboardShortcut("n", modifiers: [])
                Button("Toggle Worktree Pane") { store.rightPaneCollapsed.toggle() }
                    .keyboardShortcut("\\", modifiers: [.command])
                Button("Focus Filter") { store.focusFilterRequest = UUID() }
                    .keyboardShortcut("/", modifiers: [])
                Divider()
                Button("Show Onboarding") { store.openOnboarding() }
            }
        }

        // Cmd+, settings sheet — switch API base between cloud and localhost
        // without rebuilding the .app bundle.
        Settings {
            SettingsView()
                .environmentObject(store)
        }
    }
}
