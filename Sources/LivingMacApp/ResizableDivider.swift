// ResizableDivider: a 6px hit-target divider with a vertical drag gesture.
// Used between OrchestratorView's panes so the user can size sidebar and
// worktree pane to taste. Keeps the visible 1px line from `Divider`.

import SwiftUI

struct ResizableDivider: View {
    @Binding var width: CGFloat
    let min: CGFloat
    let max: CGFloat
    /// Direction: a leading drag (negative dx) widens the LEFT pane when this
    /// divider sits on its right edge. Pass `.leadingPane` for the sidebar
    /// divider, `.trailingPane` for the right-pane divider (drag widens the
    /// RIGHT pane).
    enum Side { case leadingPane, trailingPane }
    let side: Side

    @State private var hovering: Bool = false
    @State private var startWidth: CGFloat? = nil

    var body: some View {
        ZStack {
            // Visible hairline (matches existing Divider styling).
            Rectangle()
                .fill(Theme.border)
                .frame(width: 1)
            // Hit target — wider than the visible line so users can grab it.
            Rectangle()
                .fill(hovering ? Theme.mint.opacity(0.25) : Color.clear)
                .frame(width: 6)
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if startWidth == nil { startWidth = width }
                            let base = startWidth ?? width
                            let dx = value.translation.width
                            let raw: CGFloat
                            switch side {
                            case .leadingPane:  raw = base + dx
                            case .trailingPane: raw = base - dx
                            }
                            width = Swift.min(Swift.max(raw, min), max)
                        }
                        .onEnded { _ in startWidth = nil }
                )
        }
        .frame(width: 6)
        .background(Cursor.resizeLeftRight)
    }
}

/// Sets the macOS resize cursor when the view is hovered. Wraps an
/// NSViewRepresentable so we can call `addCursorRect`.
private struct Cursor: NSViewRepresentable {
    static var resizeLeftRight: Cursor { Cursor() }

    func makeNSView(context: Context) -> CursorTrackingView {
        CursorTrackingView()
    }
    func updateNSView(_ nsView: CursorTrackingView, context: Context) {}
}

final class CursorTrackingView: NSView {
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeLeftRight)
    }
}
