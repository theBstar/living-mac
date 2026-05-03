// ConnectionsPane: shows the team's data-source connections (Notion, Google
// Docs, GitHub) at a glance. Backend connection state lives at
// /api/orgs/{orgId}/connectors but the actual OAuth setup lives on the web
// frontend — clicking "Connect" opens the appropriate page in the browser.

import SwiftUI
import AppKit
import LivingMacCore

struct ConnectionsPane: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Connections")
                    .font(.system(.title2, design: .monospaced).bold())
                    .foregroundColor(Theme.text)
                Spacer()
                if let org = store.currentOrgId {
                    Text("org \(String(org.prefix(8)))")
                        .font(Theme.monoSm).foregroundColor(Theme.textDim)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Divider().background(Theme.border)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Data sources Living can fetch context from. OAuth setup happens on the Numen web app — click Connect to open it in your browser.")
                        .font(Theme.monoSm)
                        .foregroundColor(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)

                    ConnectorCard(
                        name: "Notion",
                        icon: "doc.text",
                        description: "PRDs, design docs, internal RFCs",
                        url: connectURL(path: "/connections/notion")
                    )
                    ConnectorCard(
                        name: "Google Docs",
                        icon: "doc.richtext",
                        description: "Architecture decisions, RFCs, meeting notes",
                        url: connectURL(path: "/connections/gdocs")
                    )
                    ConnectorCard(
                        name: "GitHub",
                        icon: "chevron.left.forwardslash.chevron.right",
                        description: "Repo metadata, issues, PR history",
                        url: connectURL(path: "/connections/github")
                    )
                    ConnectorCard(
                        name: "Slack",
                        icon: "bubble.left.and.bubble.right",
                        description: "Decision threads — coming soon",
                        url: nil
                    )

                    Spacer(minLength: 0)
                }
                .padding(16)
            }
        }
        .background(Theme.bg)
    }

    private func connectURL(path: String) -> URL? {
        let frontend = AppStore.frontendBase(for: store.apiBase)
        let trimmed = frontend.hasSuffix("/") ? String(frontend.dropLast()) : frontend
        return URL(string: "\(trimmed)\(path)")
    }
}

private struct ConnectorCard: View {
    let name: String
    let icon: String
    let description: String
    let url: URL?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundColor(url == nil ? Theme.textDim : Theme.mint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).foregroundColor(Theme.text)
                Text(description)
                    .font(Theme.monoSm).foregroundColor(Theme.textDim)
            }
            Spacer()
            if let url = url {
                Button(action: { NSWorkspace.shared.open(url) }) {
                    Text("Open")
                        .font(Theme.monoSm)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Theme.mint.opacity(0.18))
                        .foregroundColor(Theme.mint)
                        .cornerRadius(4)
                }
                .buttonStyle(.plain)
            } else {
                Text("soon")
                    .font(Theme.monoSm).foregroundColor(Theme.textDim)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Theme.panel).cornerRadius(3)
            }
        }
        .padding(12)
        .background(Theme.panel)
        .cornerRadius(6)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.border, lineWidth: 1))
    }
}
