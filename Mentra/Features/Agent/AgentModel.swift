import Foundation

struct AgentTerminal: Equatable {
    var tty: String?
    var bundleID: String?
}

struct AgentEvent: Equatable {
    enum Kind: Equatable {
        case promptSubmitted
        case toolStarted(ToolUse)
        case toolFinished
        case notification(NotificationKind, message: String)
        case compactionStarted(manual: Bool)
        case sessionStarted(afterCompaction: Bool)
        case subagentStopped
        case stopped
        case sessionEnded
    }

    enum NotificationKind: Equatable {
        case request
        case idle
        case other
    }

    var sessionID: String
    var time: Date
    var cwd: String?
    var terminal: AgentTerminal
    var kind: Kind
}

struct ToolUse: Equatable {
    var name: String
    var filePath: String?
    var command: String?
    var description: String?
}

extension ToolUse {
    static let labelLimit = 24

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

struct AgentSession: Equatable, Identifiable {
    enum Phase: Equatable {
        case ready
        case working(Step, since: Date)
        case done(duration: TimeInterval?)
    }

    enum Step: Equatable {
        case thinking
        case tool(String)
        case compacting(manual: Bool)
        case needsYou(String)
    }

    enum Status: Int, Comparable {
        case needsYou, working, done, ready

        static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    let id: String
    fileprivate(set) var name: String?
    private(set) var cwd: String?
    private(set) var terminal: AgentTerminal
    private(set) var phase: Phase
    private(set) var statusChanged: Date
    private(set) var lastEvent: Date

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
            guard case .working = phase else { return nil }
            return working(.needsYou(message), at: event.time)
        case .notification(.other, _), .subagentStopped, .sessionEnded:
            return nil
        case .compactionStarted(let manual):
            return working(.compacting(manual: manual), at: event.time)
        case .sessionStarted(afterCompaction: false):
            return .ready
        case .sessionStarted(afterCompaction: true):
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

    private func working(_ step: Step, at time: Date) -> Phase {
        if case .working(_, let since) = phase { return .working(step, since: since) }
        return .working(step, since: time)
    }
}

extension AgentSession {
    static let workingTimeout: TimeInterval = 15 * 60
    static let restingTimeout: TimeInterval = 10 * 60

    var status: Status {
        switch phase {
        case .ready: .ready
        case .working(.needsYou, _): .needsYou
        case .working: .working
        case .done: .done
        }
    }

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

    var title: String { name ?? project }

    private var project: String {
        guard let cwd else { return "Claude Code" }
        let folder = cwd.components(separatedBy: "/.claude/worktrees/")[0]
        let name = (folder as NSString).lastPathComponent
        return name.isEmpty ? cwd : name
    }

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

    static func durationText(_ duration: TimeInterval) -> String {
        let seconds = max(Int(duration.rounded()), 0)
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)m \(seconds % 60)s" }
        return "\(seconds / 3600)h \(seconds % 3600 / 60)m"
    }
}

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

    mutating func rename(_ names: [AgentSession.ID: String]) {
        for (id, name) in names { sessions[id]?.name = name }
    }

    func pruned(at now: Date) -> AgentBoard {
        var board = self
        board.sessions = sessions.filter { !$0.value.isExpired(at: now) }
        return board
    }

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

    func listed(includingResting: Bool) -> [AgentSession] {
        sessions.values
            .filter { includingResting || $0.urgency != nil }
            .sorted { ($0.status, $1.statusChanged, $0.id) < ($1.status, $0.statusChanged, $1.id) }
    }
}

enum AgentText {
    static func firstLine(_ text: String?) -> String? {
        let line = text?
            .split(whereSeparator: \.isNewline)
            .lazy
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            .first { !$0.isEmpty }
        return line
    }

    static func clip(_ text: String, to limit: Int) -> String {
        text.count <= limit ? text : String(text.prefix(limit - 1)) + "…"
    }
}
