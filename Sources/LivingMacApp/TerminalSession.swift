// TerminalSession: one PTY tab in a task. Each task starts with one
// `agent` session (the spawned runtime) and may have N `shell` sessions
// (interactive shells in the same worktree cwd) opened via the "+" button.

import Foundation
import LivingMacCore

final class TerminalSession: Identifiable, ObservableObject {
    enum Kind { case agent, shell }

    let id: String
    let kind: Kind
    var label: String
    let pty: PTYProcess
    let cwd: URL

    @Published var isAlive: Bool = true

    init(id: String = UUID().uuidString,
         kind: Kind,
         label: String,
         pty: PTYProcess,
         cwd: URL) {
        self.id = id
        self.kind = kind
        self.label = label
        self.pty = pty
        self.cwd = cwd
    }
}
