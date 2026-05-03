// SettingsPane: full-pane variant of SettingsView. Wraps SettingsPaneContent
// in a pane shell with a header bar.

import SwiftUI

struct SettingsPane: View {
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Settings")
                    .font(.system(.title2, design: .monospaced).bold())
                    .foregroundColor(Theme.text)
                Spacer()
                Text("⌘, also opens the sheet")
                    .font(Theme.monoSm).foregroundColor(Theme.textDim)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Divider().background(Theme.border)
            SettingsPaneContent()
        }
    }
}
