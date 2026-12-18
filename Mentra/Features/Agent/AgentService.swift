import AppKit
import Foundation
import Observation
import notify
import os

extension Prefs {
    /// The user turned on Claude Code in the Agents pane, which installed Mentra's hook.
    static let agentClaudeCode = PrefKey("agent.claudeCode", false)
    static let agentShowFinished = PrefKey("agent.showFinished", true)
}

/// Follows Claude Code sessions through their hook events and owns Mentra's hook in Claude Code's settings.
@MainActor
@Observable
final class AgentService {
    private(set) var board = AgentBoard()
    /// What the Agents pane shows about the hook. Refreshed when the pane appears and after each change.
    private(set) var hookStatus = ClaudeHookStatus.off

    @ObservationIgnored private let inbox: AgentInbox
    @ObservationIgnored private let settings: ClaudeSettings
    @ObservationIgnored private var notifyToken = NOTIFY_TOKEN_INVALID
    @ObservationIgnored private var terminationObserver: NSObjectProtocol?
    @ObservationIgnored private let log = Logger(subsystem: "app.mentra.Mentra", category: "agent")

    init(inbox: AgentInbox = .user, settings: ClaudeSettings = .user) {
        self.inbox = inbox
        self.settings = settings
    }

    /// Non-nil while an agent session should hold the compact island open.
    var activity: ActivityCandidate? { board.activity }

    /// True when there is at least one session worth listing on the Agents page.
    var hasSessions: Bool { !sessions(includingResting: Prefs.get(Prefs.agentShowFinished)).isEmpty }

    /// The session the compact island stands for.
    var lead: AgentSession? { board.lead }

    var isClaudeCodeEnabled: Bool { Prefs.get(Prefs.agentClaudeCode) }

    func sessions(includingResting: Bool) -> [AgentSession] {
        board.listed(includingResting: includingResting)
    }

    func start() {
        guard notifyToken == NOTIFY_TOKEN_INVALID else { return }
        notify_register_dispatch(AgentInbox.notificationName, &notifyToken, .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.drain() }
        }
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.inbox.close() }
        }
        if isClaudeCodeEnabled {
            do {
                try inbox.installScript()
            } catch {
                log.error("Could not write the hook script: \(error.localizedDescription, privacy: .public)")
            }
            openInbox()
            drain()
        }
        // A safety net for missed notifications, and the clock that expires quiet sessions.
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard let self else { return }
                if self.isClaudeCodeEnabled {
                    self.openInbox()
                    self.drain()
                }
                self.prune()
            }
        }
    }

    // MARK: Claude Code hook

    /// Turns Claude Code on or off: installs Mentra's hook in ~/.claude/settings.json, or removes exactly its own entries.
    /// The only path that changes the hook, so Mentra never installs it behind the user's back.
    func setClaudeCode(_ enabled: Bool) {
        do {
            if enabled {
                try inbox.installScript()
                try inbox.open(pid: ProcessInfo.processInfo.processIdentifier)
                try settings.install(command: inbox.hookCommand)
            } else {
                inbox.close()
                board = AgentBoard()
                try settings.uninstall()
            }
            Prefs.set(Prefs.agentClaudeCode, enabled)
            refreshHookStatus()
        } catch {
            inbox.close()
            Prefs.set(Prefs.agentClaudeCode, false)
            hookStatus = .failed(error.localizedDescription)
        }
    }

    /// Removes hook entries left in settings.json while Claude Code is off, as after Reset All Settings.
    func removeLeftoverHook() {
        do {
            try settings.uninstall()
            refreshHookStatus()
        } catch {
            hookStatus = .failed(error.localizedDescription)
        }
    }

    func refreshHookStatus() {
        hookStatus = ClaudeHookStatus(
            claudeInstalled: settings.isClaudeInstalled,
            enabled: isClaudeCodeEnabled,
            coverage: Result { try settings.coverage() }
        )
    }

    // MARK: Sessions

    /// Brings the app the session runs in to the front. Launch Services activates it; Mentra sends no Apple Events.
    func bringToFront(_ session: AgentSession) {
        guard let bundleID = session.terminal.bundleID,
              let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        else { return }
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }

    private func openInbox() {
        do {
            try inbox.open(pid: ProcessInfo.processInfo.processIdentifier)
        } catch {
            log.error("Could not open the agent inbox: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func drain() {
        let now = Date()
        let events = inbox.drain(now: now)
        guard !events.isEmpty else { return }
        var next = board
        for event in events { next.apply(event) }
        board = next.pruned(at: now)
    }

    private func prune() {
        let pruned = board.pruned(at: Date())
        if pruned != board { board = pruned }
    }
}

extension AgentInbox {
    /// ~/Library/Application Support/Mentra/agent
    static var user: AgentInbox {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return AgentInbox(directory: support.appendingPathComponent("Mentra/agent", isDirectory: true))
    }
}

extension ClaudeSettings {
    /// ~/.claude
    static var user: ClaudeSettings {
        ClaudeSettings(directory: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude", isDirectory: true))
    }
}

#if DEBUG
extension AgentService {
    /// Debug builds only: applies events as if Claude Code's hooks had fired, without touching Claude Code.
    func preview(_ events: [AgentEvent]) {
        var next = board
        for event in events { next.apply(event) }
        board = next
    }
}
#endif
