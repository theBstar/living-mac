// Settings sheet — shares its body with the SettingsPane via
// SettingsPaneContent. The Cmd+, shortcut still opens this sheet (legacy
// affordance from the spike); the sidebar entry routes to SettingsPane.

import SwiftUI

struct SettingsView: View {
    var body: some View {
        SettingsPaneContent()
            .frame(width: 580, height: 480)
            .background(Theme.bg)
            .preferredColorScheme(.dark)
    }
}
