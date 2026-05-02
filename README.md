# Living Mac

Native macOS orchestrator for the Living spike. Manages git worktrees on the
user's machine, spawns locally-installed agent CLIs (`claude-code`, `codex`,
`cursor`) inside each worktree, captures their stdout/stderr in a live terminal
pane, and syncs task lifecycle to the Numen cloud backend over HTTPS.

This repo implements Lane D of the Living vision spike. The cloud (FastAPI +
MCP server + connectors + graph storage) lives in a separate repo.

## What it does

- Provisions an isolated worktree per task at `~/wt/<org_id>/<task_id>-<slug>`
- Spawns whichever agent runtime the user picked, injecting
  `LIVING_MCP_URL` + `LIVING_MCP_TOKEN` env vars so the agent can call
  `get_context` against the Numen MCP server
- Streams stdout/stderr line by line into the in-app terminal pane
- Forwards user intervention text from the terminal footer to the agent's stdin
- Reconciles orphan worktrees on launch (force-quit recovery)
- Enforces a configurable disk-usage cap and a 7-day TTL on archived worktrees
- Stores the Living MCP API key in the macOS Keychain
- Queues task lifecycle events locally and replays them to the cloud on
  reconnect

## Layout

```
LivingMac/
  Package.swift                # SPM-first; opens directly in Xcode
  Sources/
    LivingMacCore/             # All non-UI logic, fully unit-testable
      WorktreeManager.swift
      AgentSubprocess.swift
      NumenClient.swift
      KeychainAuth.swift
      EventQueue.swift
      Models.swift
      ...
    LivingMacApp/              # SwiftUI app + URL scheme handling
      LivingMacApp.swift
      Views/
  Tests/
    LivingMacTests/            # XCTest suite covering every Core module
```

## Build

```
cd ~/Desktop/workspace/living-mac
swift build
swift test
```

To open in Xcode: `xed Package.swift` or `open Package.swift`.

## Runtime requirements

- macOS 13+
- Swift 5.9+
- Locally-installed agent CLI of choice on `$PATH` (`claude-code`, `codex`,
  or `cursor`). Living does not bundle these.

## What is reused from Emdash

Emdash (https://github.com/generalaction/emdash) is an Electron + TypeScript
app. Direct code reuse is impossible across runtimes. The conceptual model
(workspaces map to git worktrees, a PTY session wraps each agent process,
terminals subscribe to the PTY's output stream, lifecycle events flow through
a registry) is carried over and reimplemented in Swift. See the PR description
for the findings memo.

## Status

Spike scope. Single trusted user (Priyanshu at LaunchDarkly). Production
hardening (code signing, notarization, auto-updater, App Store packaging) is
explicitly out of scope.
