// PTYTerminalView: SwiftUI wrapper around SwiftTerm's `TerminalView` (NSView)
// driven by a `PTYProcess` from LivingMacCore. Subscribes to `pty.output`
// for raw bytes and forwards user keystrokes back via `pty.write`.
//
// Used for both agent and user-shell terminal sessions in the WorktreePane.

import SwiftUI
import AppKit
import Combine
import SwiftTerm
import LivingMacCore

struct PTYTerminalView: NSViewRepresentable {
    let pty: PTYProcess
    let scrollback: Int

    init(pty: PTYProcess, scrollback: Int = 10_000) {
        self.pty = pty
        self.scrollback = scrollback
    }

    func makeNSView(context: Context) -> SwiftTerm.TerminalView {
        let view = SwiftTerm.TerminalView()
        view.terminalDelegate = context.coordinator
        view.nativeBackgroundColor = NSColor(
            calibratedRed: 0.07, green: 0.08, blue: 0.09, alpha: 1.0
        )
        view.nativeForegroundColor = NSColor(
            calibratedRed: 0.86, green: 0.89, blue: 0.91, alpha: 1.0
        )
        view.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        view.getTerminal().changeScrollback(scrollback)

        // Wire raw PTY bytes → terminal renderer.
        context.coordinator.bind(view: view, pty: pty)
        return view
    }

    func updateNSView(_ nsView: SwiftTerm.TerminalView, context: Context) {
        // Nothing reactive to push down — bytes flow via Combine subscription.
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(pty: pty)
    }

    final class Coordinator: NSObject, TerminalViewDelegate {
        let pty: PTYProcess
        private weak var view: SwiftTerm.TerminalView?
        private var bag = Set<AnyCancellable>()

        init(pty: PTYProcess) {
            self.pty = pty
        }

        func bind(view: SwiftTerm.TerminalView, pty: PTYProcess) {
            self.view = view
            pty.output
                .receive(on: RunLoop.main)
                .sink { [weak view] data in
                    guard let view = view else { return }
                    let bytes = [UInt8](data)
                    view.feed(byteArray: bytes[...])
                }
                .store(in: &bag)
        }

        // MARK: TerminalViewDelegate

        func send(source: SwiftTerm.TerminalView, data: ArraySlice<UInt8>) {
            pty.write(data)
        }

        func sizeChanged(source: SwiftTerm.TerminalView, newCols: Int, newRows: Int) {
            pty.resize(cols: UInt16(newCols), rows: UInt16(newRows))
        }

        func scrolled(source: SwiftTerm.TerminalView, position: Double) {
            // no-op
        }

        func setTerminalTitle(source: SwiftTerm.TerminalView, title: String) {
            // Reserved for a future task-detail header binding.
        }

        func hostCurrentDirectoryUpdate(source: SwiftTerm.TerminalView, directory: String?) {
            // Reserved for a future "follow agent's cwd" affordance.
        }

        func clipboardCopy(source: SwiftTerm.TerminalView, content: Data) {
            if let s = String(data: content, encoding: .utf8) {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.writeObjects([s as NSString])
            }
        }

        func rangeChanged(source: SwiftTerm.TerminalView, startY: Int, endY: Int) {
            // no-op
        }

        func requestOpenLink(source: SwiftTerm.TerminalView, link: String, params: [String: String]) {
            if let url = URL(string: link) {
                NSWorkspace.shared.open(url)
            }
        }

        func bell(source: SwiftTerm.TerminalView) {
            NSSound.beep()
        }

        func iTermContent(source: SwiftTerm.TerminalView, content: ArraySlice<UInt8>) {
            // Reserved hook for parsing OSC 1337 (iTerm2) content for the
            // structured event sidecar in a future iteration.
        }
    }
}
