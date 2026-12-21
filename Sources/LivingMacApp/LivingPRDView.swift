// Native SwiftUI rendering of the Living PRD (numen.team product wiki).
// Hits /api/orgs/{org}/wiki for landing, /wiki/features/{slug}, /wiki/concepts/{slug}.
//
// Layout: master/detail. Left rail = features list (reuses panel area).
// Right area = either landing (summary + stats), feature detail, or concept detail.

import SwiftUI
import LivingMacCore

struct LivingPRDPane: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        HStack(spacing: 0) {
            // Feature/topic rail
            FeatureRail()
                .frame(width: 260)
                .background(Theme.panel)
            Divider().background(Theme.border)

            // Detail area
            Group {
                if store.wikiLandingLoading && store.wikiLanding == nil {
                    LoadingPlaceholder(text: "loading living prd…")
                } else if let err = store.wikiLandingError, store.wikiLanding == nil {
                    WikiLandingErrorView(message: err)
                } else if let slug = store.openFeatureSlug {
                    FeatureDetailView(slug: slug)
                } else if let slug = store.openConceptSlug {
                    ConceptDetailView(slug: slug)
                } else {
                    WikiLandingView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.bg)
        }
        .task {
            if store.wikiLanding == nil { await store.refreshWikiLanding() }
        }
    }
}

// MARK: - Rail

struct FeatureRail: View {
    @EnvironmentObject var store: AppStore
    @State private var search: String = ""

    private var filtered: [WikiFeatureBrief] {
        let items = store.wikiLanding?.features ?? []
        if search.isEmpty { return items }
        let q = search.lowercased()
        return items.filter { $0.title.lowercased().contains(q) || $0.domainGroup.lowercased().contains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("filter features…", text: $search)
                    .textFieldStyle(.plain)
                    .font(Theme.monoSm)
                    .padding(6)
                    .background(Theme.panelAlt)
                    .cornerRadius(4)
            }
            .padding(10)

            Button(action: { store.closeWikiDetail() }) {
                HStack {
                    Text("⌂ overview")
                        .font(Theme.monoSm)
                        .foregroundColor(store.openFeatureSlug == nil && store.openConceptSlug == nil ? Theme.mint : Theme.textDim)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(groupedByDomain(filtered), id: \.0) { domain, items in
                        Text(domain.isEmpty ? "uncategorized" : domain)
                            .font(Theme.monoSm)
                            .foregroundColor(Theme.textDim)
                            .padding(.horizontal, 14)
                            .padding(.top, 10)
                            .padding(.bottom, 4)
                        ForEach(items) { f in
                            FeatureRailRow(feature: f, selected: store.openFeatureSlug == f.slug)
                                .onTapGesture { store.openFeature(slug: f.slug) }
                        }
                    }
                    if filtered.isEmpty && store.wikiLanding != nil {
                        Text("no features yet")
                            .font(Theme.monoSm)
                            .foregroundColor(Theme.textDim)
                            .padding(14)
                    }
                }
            }
        }
    }

    private func groupedByDomain(_ items: [WikiFeatureBrief]) -> [(String, [WikiFeatureBrief])] {
        var dict: [String: [WikiFeatureBrief]] = [:]
        var order: [String] = []
        for f in items {
            let key = f.domainGroup
            if dict[key] == nil { order.append(key) }
            dict[key, default: []].append(f)
        }
        return order.map { ($0, dict[$0] ?? []) }
    }
}

struct FeatureRailRow: View {
    let feature: WikiFeatureBrief
    let selected: Bool

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(feature.status == "active" ? Theme.mint : Theme.textDim)
                .frame(width: 6, height: 6)
            Text(feature.title)
                .font(Theme.mono)
                .foregroundColor(selected ? Theme.mint : Theme.text)
                .lineLimit(1)
            Spacer()
            if feature.prdCount > 0 {
                Text("\(feature.prdCount)")
                    .font(Theme.monoSm)
                    .foregroundColor(Theme.textDim)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(selected ? Theme.panelAlt : Color.clear)
        .contentShape(Rectangle())
    }
}

// MARK: - Landing

struct WikiLandingView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("living prd")
                            .font(.system(.title, design: .monospaced).bold())
                            .foregroundColor(Theme.text)
                        if let g = store.wikiLanding?.summary.generatedAt {
                            Text("synthesized · \(g)")
                                .font(Theme.monoSm)
                                .foregroundColor(Theme.textDim)
                        }
                    }
                    Spacer()
                    Button(action: { store.regenerateWiki() }) {
                        HStack(spacing: 6) {
                            Image(systemName: store.wikiGenerating ? "arrow.triangle.2.circlepath" : "sparkles")
                            Text(store.wikiGenerating ? "regenerating…" : "regenerate")
                                .font(Theme.monoSm)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Theme.mint.opacity(0.18))
                        .foregroundColor(Theme.mint)
                        .cornerRadius(4)
                    }
                    .buttonStyle(.plain)
                    .disabled(store.wikiGenerating)
                }

                if let summary = store.wikiLanding?.summary, !summary.summary.isEmpty {
                    Text(MarkdownAttributed.render(summary.summary))
                        .font(Theme.mono)
                        .foregroundColor(Theme.text)
                        .textSelection(.enabled)
                } else {
                    Text("No product summary yet. Click regenerate to synthesize from your PRDs.")
                        .font(Theme.mono)
                        .foregroundColor(Theme.textDim)
                }

                if let stats = store.wikiLanding?.stats {
                    StatsRow(stats: stats)
                }

                FeatureGrid()
            }
            .padding(28)
        }
    }
}

struct StatsRow: View {
    let stats: WikiStats

    var body: some View {
        HStack(spacing: 12) {
            StatPill(label: "features", value: stats.totalFeatures, color: Theme.mint)
            StatPill(label: "active", value: stats.active, color: Theme.blue)
            StatPill(label: "planned", value: stats.planned, color: Theme.purple)
            StatPill(label: "manual edits", value: stats.manualEdits, color: Theme.textDim)
            StatPill(label: "concepts", value: stats.conceptCount, color: Theme.mint)
        }
    }
}

struct StatPill: View {
    let label: String
    let value: Int
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(.system(.title3, design: .monospaced).bold())
                .foregroundColor(color)
            Text(label)
                .font(Theme.monoSm)
                .foregroundColor(Theme.textDim)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.panel)
        .cornerRadius(4)
    }
}

struct FeatureGrid: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("features")
                .font(Theme.monoSm)
                .foregroundColor(Theme.textDim)
            let cols = [GridItem(.adaptive(minimum: 240, maximum: 340), spacing: 12)]
            LazyVGrid(columns: cols, alignment: .leading, spacing: 12) {
                ForEach(store.wikiLanding?.features ?? []) { f in
                    Button(action: { store.openFeature(slug: f.slug) }) {
                        FeatureCard(feature: f)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct FeatureCard: View {
    let feature: WikiFeatureBrief

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(feature.status == "active" ? Theme.mint : Theme.textDim)
                    .frame(width: 6, height: 6)
                Text(feature.title)
                    .font(.system(.body, design: .monospaced).bold())
                    .foregroundColor(Theme.text)
                Spacer()
                if feature.isManual {
                    Text("manual")
                        .font(Theme.monoSm)
                        .foregroundColor(Theme.purple)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Theme.purple.opacity(0.15))
                        .cornerRadius(2)
                }
            }
            if !feature.description.isEmpty {
                Text(feature.description)
                    .font(Theme.monoSm)
                    .foregroundColor(Theme.textDim)
                    .lineLimit(3)
            }
            HStack(spacing: 8) {
                if !feature.domainGroup.isEmpty {
                    Text(feature.domainGroup)
                        .font(Theme.monoSm)
                        .foregroundColor(Theme.blue)
                }
                Text("\(feature.prdCount) prd refs")
                    .font(Theme.monoSm)
                    .foregroundColor(Theme.textDim)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel)
        .cornerRadius(6)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Theme.border, lineWidth: 1)
        )
    }
}

// MARK: - Feature detail

struct FeatureDetailView: View {
    @EnvironmentObject var store: AppStore
    let slug: String

    var body: some View {
        Group {
            if store.featureDetailLoading {
                LoadingPlaceholder(text: "loading feature…")
            } else if let err = store.featureDetailError {
                ErrorPlaceholder(text: err, retry: { store.openFeature(slug: slug) })
            } else if let f = store.featureDetail {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        backLink
                        headerBlock(feature: f)
                        if !f.summary.isEmpty {
                            Text("summary").font(Theme.monoSm).foregroundColor(Theme.textDim)
                            Text(MarkdownAttributed.render(f.summary))
                                .textSelection(.enabled)
                        }
                        if !f.description.isEmpty {
                            Text("description").font(Theme.monoSm).foregroundColor(Theme.textDim)
                            Text(MarkdownAttributed.render(f.description))
                                .textSelection(.enabled)
                        }
                        if !f.prdReferences.isEmpty {
                            sectionHeader("source prds")
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(f.prdReferences, id: \.entityId) { ref in
                                    PrdReferenceRow(ref: ref)
                                }
                            }
                        }
                        if !f.concepts.isEmpty {
                            sectionHeader("concepts")
                            FlowChips(items: f.concepts.map { $0.term }, color: Theme.purple) { idx in
                                store.openConcept(slug: f.concepts[idx].slug)
                            }
                        }
                        if !f.relatedFeatures.isEmpty {
                            sectionHeader("related features")
                            FlowChips(items: f.relatedFeatures.map { $0.title }, color: Theme.blue) { idx in
                                store.openFeature(slug: f.relatedFeatures[idx].slug)
                            }
                        }
                    }
                    .padding(28)
                }
            }
        }
        .onChange(of: slug) { _ in store.openFeature(slug: slug) }
    }

    private var backLink: some View {
        Button(action: { store.closeWikiDetail() }) {
            Text("← overview")
                .font(Theme.monoSm)
                .foregroundColor(Theme.textDim)
        }
        .buttonStyle(.plain)
    }

    private func headerBlock(feature: WikiFeatureDetail) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Circle()
                    .fill(feature.status == "active" ? Theme.mint : Theme.textDim)
                    .frame(width: 8, height: 8)
                Text(feature.title)
                    .font(.system(.title, design: .monospaced).bold())
            }
            HStack(spacing: 8) {
                if !feature.domainGroup.isEmpty {
                    Text(feature.domainGroup)
                        .font(Theme.monoSm)
                        .foregroundColor(Theme.blue)
                }
                Text("\(feature.prdCount) prd refs")
                    .font(Theme.monoSm)
                    .foregroundColor(Theme.textDim)
                if feature.isManual {
                    Text("manual edits preserved")
                        .font(Theme.monoSm)
                        .foregroundColor(Theme.purple)
                }
            }
        }
    }

    private func sectionHeader(_ s: String) -> some View {
        Text(s)
            .font(Theme.monoSm)
            .foregroundColor(Theme.textDim)
            .padding(.top, 4)
    }
}

struct PrdReferenceRow: View {
    let ref: WikiPrdReference

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Circle()
                    .fill(ref.confidence == "extracted" ? Theme.mint : Theme.purple)
                    .frame(width: 6, height: 6)
                Text(ref.prdTitle.isEmpty ? ref.entityId : ref.prdTitle)
                    .font(Theme.mono)
                    .foregroundColor(Theme.text)
                Spacer()
                Text(ref.confidence)
                    .font(Theme.monoSm)
                    .foregroundColor(Theme.textDim)
            }
            if !ref.sectionSlugs.isEmpty {
                Text(ref.sectionSlugs.joined(separator: " · "))
                    .font(Theme.monoSm)
                    .foregroundColor(Theme.textDim)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel)
        .cornerRadius(4)
    }
}

// MARK: - Concept detail

struct ConceptDetailView: View {
    @EnvironmentObject var store: AppStore
    let slug: String

    var body: some View {
        Group {
            if store.conceptDetailLoading {
                LoadingPlaceholder(text: "loading concept…")
            } else if let err = store.conceptDetailError {
                ErrorPlaceholder(text: err, retry: { store.openConcept(slug: slug) })
            } else if let c = store.conceptDetail {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Button(action: { store.closeWikiDetail() }) {
                            Text("← overview")
                                .font(Theme.monoSm)
                                .foregroundColor(Theme.textDim)
                        }
                        .buttonStyle(.plain)
                        Text(c.term)
                            .font(.system(.title, design: .monospaced).bold())
                        if !c.definition.isEmpty {
                            Text(MarkdownAttributed.render(c.definition))
                                .textSelection(.enabled)
                        }
                        if !c.features.isEmpty {
                            Text("appears in features")
                                .font(Theme.monoSm)
                                .foregroundColor(Theme.textDim)
                            FlowChips(items: c.features.map { $0.title }, color: Theme.blue) { idx in
                                store.openFeature(slug: c.features[idx].slug)
                            }
                        }
                        if !c.prdReferences.isEmpty {
                            Text("source prds")
                                .font(Theme.monoSm)
                                .foregroundColor(Theme.textDim)
                            ForEach(c.prdReferences, id: \.entityId) { ref in
                                PrdReferenceRow(ref: ref)
                            }
                        }
                    }
                    .padding(28)
                }
            }
        }
        .onChange(of: slug) { _ in store.openConcept(slug: slug) }
    }
}

// MARK: - Helpers

struct FlowChips: View {
    let items: [String]
    let color: Color
    let onTap: (Int) -> Void

    var body: some View {
        // Simple wrapping using LazyVGrid with adaptive minimum width.
        let cols = [GridItem(.adaptive(minimum: 80, maximum: 220), spacing: 6)]
        LazyVGrid(columns: cols, alignment: .leading, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { idx, label in
                Button(action: { onTap(idx) }) {
                    Text(label)
                        .font(Theme.monoSm)
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .foregroundColor(color)
                        .background(color.opacity(0.12))
                        .cornerRadius(3)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct LoadingPlaceholder: View {
    let text: String
    var body: some View {
        VStack(spacing: 8) {
            Spacer()
            ProgressView()
            Text(text).font(Theme.monoSm).foregroundColor(Theme.textDim)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ErrorPlaceholder: View {
    let text: String
    let retry: () -> Void
    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            Text(text).font(Theme.mono).foregroundColor(Theme.red)
            Button(action: retry) {
                Text("retry")
                    .font(Theme.monoSm)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Theme.panel)
                    .foregroundColor(Theme.text)
                    .cornerRadius(4)
            }
            .buttonStyle(.plain)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Landing-error pane with context-aware actions. Surfaces sign-in / settings
/// shortcuts when the underlying problem is a missing or expired token,
/// so the retry button is not the only escape hatch.
struct WikiLandingErrorView: View {
    @EnvironmentObject var store: AppStore
    let message: String

    private var needsSignIn: Bool {
        let lower = message.lowercased()
        return lower.contains("sign in") || lower.contains("unauthorized")
    }

    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            Text(message).font(Theme.mono).foregroundColor(Theme.red)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Text("Connected to: \(store.apiBase)")
                .font(Theme.monoSm).foregroundColor(Theme.textDim)
            HStack(spacing: 8) {
                if needsSignIn {
                    Button(action: { store.showLoginPrompt() }) {
                        Text("sign in")
                            .font(Theme.monoSm)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Theme.mint.opacity(0.18))
                            .foregroundColor(Theme.mint)
                            .cornerRadius(4)
                    }
                    .buttonStyle(.plain)
                }
                Button(action: { Task { await store.refreshWikiLanding() } }) {
                    Text("retry")
                        .font(Theme.monoSm)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Theme.panel)
                        .foregroundColor(Theme.text)
                        .cornerRadius(4)
                }
                .buttonStyle(.plain)
            }
            Text("Or open Settings (⌘,) to switch environment.")
                .font(Theme.monoSm).foregroundColor(Theme.textDim)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}


enum MarkdownAttributed {
    /// Best-effort markdown rendering. Falls back to plain text if parsing
    /// fails (very long docs sometimes hit AttributedString edge cases).
    static func render(_ s: String) -> AttributedString {
        var opts = AttributedString.MarkdownParsingOptions()
        opts.interpretedSyntax = .inlineOnlyPreservingWhitespace
        if let attr = try? AttributedString(markdown: s, options: opts) {
            return attr
        }
        return AttributedString(s)
    }
}
