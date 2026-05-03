// Settings sheet — switch the API base between cloud and localhost without
// rebuilding the .app bundle. Exposed via Cmd+, (SwiftUI Settings scene).

import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @State private var draft: String = ""
    @State private var savedFlash: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("API endpoint")
                .font(.system(.title3, design: .monospaced).bold())
                .foregroundColor(Theme.text)

            VStack(alignment: .leading, spacing: 6) {
                TextField("https://numen.team", text: $draft)
                    .textFieldStyle(.plain)
                    .font(Theme.mono)
                    .padding(8)
                    .background(Theme.panel)
                    .foregroundColor(Theme.text)
                    .cornerRadius(4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(Theme.border, lineWidth: 1)
                    )

                HStack(spacing: 8) {
                    presetButton("Cloud (numen.team)", value: AppStore.apiBaseDefault)
                    presetButton("Localhost (8001)", value: AppStore.apiBaseLocalhost)
                    Spacer()
                    Button(action: apply) {
                        Text("Apply")
                            .font(Theme.monoSm)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(Theme.mint.opacity(0.18))
                            .foregroundColor(Theme.mint)
                            .cornerRadius(4)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.return, modifiers: [.command])
                }
            }

            Divider().background(Theme.border)

            VStack(alignment: .leading, spacing: 4) {
                Text("Currently using")
                    .font(Theme.monoSm)
                    .foregroundColor(Theme.textDim)
                HStack(spacing: 8) {
                    Circle()
                        .fill(savedFlash ? Theme.mint : Theme.blue)
                        .frame(width: 8, height: 8)
                    Text(store.apiBase)
                        .font(Theme.mono)
                        .foregroundColor(Theme.text)
                        .textSelection(.enabled)
                }
            }

            Text("Changes apply immediately. Already-running tasks keep the endpoint they were dispatched against.")
                .font(Theme.monoSm)
                .foregroundColor(Theme.textDim)
                .lineLimit(nil)

            Spacer()
        }
        .padding(20)
        .frame(width: 560, height: 320)
        .background(Theme.bg)
        .preferredColorScheme(.dark)
        .onAppear { draft = store.apiBase }
    }

    private func presetButton(_ label: String, value: String) -> some View {
        Button(action: { draft = value }) {
            Text(label)
                .font(Theme.monoSm)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Theme.panel)
                .foregroundColor(Theme.text)
                .cornerRadius(4)
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(Theme.border, lineWidth: 1)
                )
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
