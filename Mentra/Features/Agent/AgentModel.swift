import Foundation

/// Where a session runs: its terminal device and the app that hosts the terminal.
struct AgentTerminal: Equatable {
    /// The controlling terminal, such as "ttys003", or nil when the agent runs without one.
    var tty: String?
    /// The bundle identifier of the app the agent was launched from, such as "com.apple.Terminal".
    var bundleID: String?
}

/// One hook event from a Claude Code session, parsed from the file the hook script wrote.
struct AgentEvent: Equatable {
    enum Kind: Equatable {
        /// UserPromptSubmit: the user sent a prompt, which starts a turn.
        case promptSubmitted
        /// PreToolUse.
        case toolStarted(ToolUse)
        /// PostToolUse.
        case toolFinished
        /// Notification.
        case notification(NotificationKind, message: String)
        /// PreCompact.
        case compactionStarted(manual: Bool)
        /// SessionStart. After a compaction the session starts again from the summary.
        case sessionStarted(afterCompaction: Bool)
        /// SubagentStop.
        case subagentStopped
        /// Stop: Claude finished its turn.
        case stopped
        /// SessionEnd.
        case sessionEnded
    }

    enum NotificationKind: Equatable {
        /// Claude needs the user to approve a tool or answer a request before it can go on.
        case request
        /// Claude finished a while ago and is still waiting for a reply.
        case idle
        /// Anything else, such as a sign-in confirmation.
        case other
    }

    var sessionID: String
    /// When the hook fired.
    var time: Date
    var cwd: String?
    var terminal: AgentTerminal
    var kind: Kind
}

/// A tool call, reduced to the inputs its label is made from.
struct ToolUse: Equatable {
    var name: String
    var filePath: String?
    var command: String?
    var description: String?
}

extension ToolUse {
    /// The longest label a tool call gets, so it fits the island.
    static let labelLimit = 24

    /// What the session does while this tool runs. A question or a plan to approve waits on the user.
    var step: AgentSession.Step {
        switch name {
        case "AskUserQuestion": .needsYou("Has a question for you")
        case "ExitPlanMode": .needsYou("Plan ready for review")
        default: .tool(label)
        }
    }

    var label: String {
        let file = filePath.map { ($0 as NSString).lastPathComponent } ?? "a file"
        let text = switch name {
        case "Edit", "MultiEdit", "NotebookEdit": "Editing \(file)"
        case "Write": "Writing \(file)"
        case "Read": "Reading \(file)"
        case "Bash", "PowerShell", "Monitor":
            AgentText.firstLine(description) ?? AgentText.firstLine(command) ?? "Running a command"
        case "Grep", "Glob", "LS", "LSP": "Searching code"
        case "WebSearch", "WebFetch": "Searching the web"
        case "Agent", "Task", "Workflow": "Running agents"
        case "TodoWrite", "TaskCreate", "TaskUpdate", "EnterPlanMode": "Planning"
        default: mcpServer.map(Self.serverLabel) ?? "Working"
        }
        return AgentText.clip(text, to: Self.labelLimit)
    }

    /// The server of an MCP tool, which Claude Code names mcp__<server>__<tool>.
    private var mcpServer: String? {
        guard name.hasPrefix("mcp__") else { return nil }
        let rest = name.dropFirst(5)
        guard let end = rest.range(of: "__") else { return nil }
        var server = String(rest[..<end.lowerBound])
        if server.hasPrefix("plugin_") { server.removeFirst("plugin_".count) }
        return server.isEmpty ? nil : server
    }

    private static func serverLabel(_ server: String) -> String {
        let label = "Using \(server) tools"
        return label.count <= labelLimit ? label : "Using \(server)"
    }
}

/// One Claude Code session as its hook events describe it. A session changes only through `apply(_:)`.
struct AgentSession: Equatable, Identifiable {
    enum Phase: Equatable {
        /// Open and waiting for a prompt.
        case ready
        /// Taking a turn that started at `since`.
        case working(Step, since: Date)
        /// Finished its turn. The duration is unknown when Mentra did not see the turn start.
        case done(duration: TimeInterval?)
    }

    /// What a working session is doing right now.
    enum Step: Equatable {
        case thinking
        case tool(String)
        case compacting(manual: Bool)
        case needsYou(String)
    }

    /// The phase without its details: what the island ranks, sorts and colors sessions by.
    enum Status: Int, Comparable {
        case needsYou, working, done, ready

        static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    let id: String
    /// The folder the session was first seen in.
    private(set) var cwd: String?
    private(set) var terminal: AgentTerminal
    private(set) var phase: Phase
    /// When `status` last changed: the session started working, needed the user, or came to rest.
    private(set) var statusChanged: Date
    private(set) var lastEvent: Date

    /// A session seen for the first time, in the state its first event leaves it.
    init(firstEvent event: AgentEvent) {
        self = AgentSession(id: event.sessionID, seenAt: event.time).apply(event)
    }

    private init(id: String, seenAt time: Date) {
        self.id = id
        terminal = AgentTerminal()
        phase = .ready
        statusChanged = time
        lastEvent = time
    }

    /// The session after `event`. SessionEnd leaves it as it is: the board removes the session.
    func apply(_ event: AgentEvent) -> AgentSession {
        var next = self
        next.lastEvent = event.time
        if next.cwd == nil, let cwd = event.cwd, !cwd.isEmpty { next.cwd = cwd }
        next.terminal = AgentTerminal(
            tty: event.terminal.tty ?? terminal.tty,
            bundleID: event.terminal.bundleID ?? terminal.bundleID
        )
        if let phase = phase(after: event) {
            next.phase = phase
            if next.status != status { next.statusChanged = event.time }
        }
        return next
    }

    /// The phase `event` moves the session to, or nil when it leaves the phase alone.
    private func phase(after event: AgentEvent) -> Phase? {
        switch event.kind {
        case .promptSubmitted:
            return .working(.thinking, since: event.time)
        case .toolStarted(let tool):
            return working(tool.step, at: event.time)
        case .toolFinished:
            return working(.thinking, at: event.time)
        case .notification(.request, let message):
            return working(.needsYou(message), at: event.time)
        case .notification(.idle, let message):
            // Claude Code sends this a minute after a turn ends. It only changes anything when Mentra
            // missed that end, as after an interrupt, which fires no Stop.
            guard case .working = phase else { return nil }
            return working(.needsYou(message), at: event.time)
        case .notification(.other, _), .subagentStopped, .sessionEnded:
            return nil
        case .compactionStarted(let manual):
            return working(.compacting(manual: manual), at: event.time)
        case .sessionStarted(afterCompaction: false):
            return .ready
        case .sessionStarted(afterCompaction: true):
            // A manual /compact runs between turns. An automatic one runs inside a turn, which then goes on.
            guard case .working(.compacting(let manual), _) = phase else { return nil }
            return manual ? .ready : working(.thinking, at: event.time)
        case .stopped:
            switch phase {
            case .working(_, let since): return .done(duration: event.time.timeIntervalSince(since))
            case .ready: return .done(duration: nil)
            case .done: return nil
            }
        }
    }

    /// `step` as part of the turn in progress, or as the start of a new turn at `time`.
    private func working(_ step: Step, at time: Date) -> Phase {
        if case .working(_, let since) = phase { return .working(step, since: since) }
        return .working(step, since: time)
    }
}

extension AgentSession {
    /// A working session silent this long most likely died with its terminal.
    static let workingTimeout: TimeInterval = 15 * 60
    /// How long a session that is done or idle stays listed.
    static let restingTimeout: TimeInterval = 10 * 60

    var status: Status {
        switch phase {
        case .ready: .ready
        case .working(.needsYou, _): .needsYou
        case .working: .working
        case .done: .done
        }
    }

    /// How much the session wants the compact island. Done and idle sessions do not hold it open.
    var urgency: ActivityCandidate.Urgency? {
        switch status {
        case .needsYou: .attention
        case .working: .ambient
        case .done, .ready: nil
        }
    }

    func isExpired(at now: Date) -> Bool {
        switch phase {
        case .working: now.timeIntervalSince(lastEvent) > Self.workingTimeout
        case .ready, .done: now.timeIntervalSince(statusChanged) > Self.restingTimeout
        }
    }

    /// The name of the folder the session runs in.
    var project: String {
        guard let cwd else { return "Claude Code" }
        let name = (cwd as NSString).lastPathComponent
        return name.isEmpty ? cwd : name
    }

    /// What the session is doing, in a few words.
    var label: String {
        switch phase {
        case .ready: "Ready"
        case .working(.thinking, _): "Thinking"
        case .working(.tool(let label), _): label
        case .working(.compacting, _): "Compacting"
        case .working(.needsYou(let message), _): message
        case .done: "Done"
        }
    }

    /// A finished turn's length: "45s", "3m 12s", "1h 5m".
    static func durationText(_ duration: TimeInterval) -> String {
        let seconds = max(Int(duration.rounded()), 0)
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)m \(seconds % 60)s" }
        return "\(seconds / 3600)h \(seconds % 3600 / 60)m"
    }
}

/// Every session Mentra knows about, keyed by session id.
struct AgentBoard: Equatable {
    private(set) var sessions: [String: AgentSession] = [:]

    mutating func apply(_ event: AgentEvent) {
        if case .sessionEnded = event.kind {
            sessions[event.sessionID] = nil
        } else if let session = sessions[event.sessionID] {
            sessions[event.sessionID] = session.apply(event)
        } else {
            sessions[event.sessionID] = AgentSession(firstEvent: event)
        }
    }

    func pruned(at now: Date) -> AgentBoard {
        var board = self
        board.sessions = sessions.filter { !$0.value.isExpired(at: now) }
        return board
    }

    /// The session the compact island stands for: the latest to need the user, else the latest to start working.
    var lead: AgentSession? {
        sessions.values
            .compactMap { session in session.urgency.map { (session, $0) } }
            .max { ($0.1, $0.0.statusChanged, $0.0.id) < ($1.1, $1.0.statusChanged, $1.0.id) }?
            .0
    }

    var activity: ActivityCandidate? {
        guard let lead, let urgency = lead.urgency else { return nil }
        return ActivityCandidate(activity: .agent, urgency: urgency, since: lead.statusChanged)
    }

    /// The sessions the Agents page lists: those that need the user, then working, done and idle ones,
    /// each group newest first. Done and idle ones only when `includingResting`.
    func listed(includingResting: Bool) -> [AgentSession] {
        sessions.values
            .filter { includingResting || $0.urgency != nil }
            .sorted { ($0.status, $1.statusChanged, $0.id) < ($1.status, $0.statusChanged, $1.id) }
    }
}

/// Text helpers for labels made from hook payloads.
enum AgentText {
    /// The first non-blank line of `text` with its runs of spaces collapsed, or nil when there is none.
    static func firstLine(_ text: String?) -> String? {
        let line = text?
            .split(whereSeparator: \.isNewline)
            .lazy
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            .first { !$0.isEmpty }
        return line
    }

    /// `text` cut to `limit` characters, ending in an ellipsis when it had to be cut.
    static func clip(_ text: String, to limit: Int) -> String {
        text.count <= limit ? text : String(text.prefix(limit - 1)) + "…"
    }
}
