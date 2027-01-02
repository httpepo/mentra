import AppKit
import Foundation
import Observation
import notify
import os

extension Prefs {
    static let agentClaudeCode = PrefKey("agent.claudeCode", false)
    static let agentShowFinished = PrefKey("agent.showFinished", true)
}

@MainActor
@Observable
final class AgentService {
    private(set) var board = AgentBoard()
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

    var activity: ActivityCandidate? { board.activity }

    var hasSessions: Bool { !sessions(includingResting: Prefs.get(Prefs.agentShowFinished)).isEmpty }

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
        var next = board
        for event in inbox.drain(now: now) { next.apply(event) }
        next = next.pruned(at: now)
        if !next.sessions.isEmpty { next.rename(settings.sessionNames()) }
        if next != board { board = next }
    }

    private func prune() {
        let pruned = board.pruned(at: Date())
        if pruned != board { board = pruned }
    }
}

extension AgentInbox {
    static var user: AgentInbox {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return AgentInbox(directory: support.appendingPathComponent("Mentra/agent", isDirectory: true))
    }
}

extension ClaudeSettings {
    static var user: ClaudeSettings {
        ClaudeSettings(directory: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude", isDirectory: true))
    }
}

#if DEBUG
extension AgentService {
    func preview(_ events: [AgentEvent]) {
        var next = board
        for event in events { next.apply(event) }
        board = next
    }
}
#endif
