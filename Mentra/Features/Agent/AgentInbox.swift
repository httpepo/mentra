import Foundation

enum ClaudeHookEvent: String, CaseIterable {
    case userPromptSubmit = "UserPromptSubmit"
    case preToolUse = "PreToolUse"
    case postToolUse = "PostToolUse"
    case notification = "Notification"
    case preCompact = "PreCompact"
    case stop = "Stop"
    case subagentStop = "SubagentStop"
    case sessionStart = "SessionStart"
    case sessionEnd = "SessionEnd"

    var matcher: String? {
        switch self {
        case .preToolUse, .postToolUse: "*"
        default: nil
        }
    }
}

struct AgentInbox {
    let directory: URL

    static let notificationName = "app.mentra.agent"
    static let scriptName = "mentra-agent-hook.sh"
    static let abandonedTempFileAge: TimeInterval = 60

    var scriptURL: URL { directory.appendingPathComponent(Self.scriptName) }
    var eventsURL: URL { directory.appendingPathComponent("events", isDirectory: true) }
    var pidURL: URL { directory.appendingPathComponent("mentra.pid") }

    var hookCommand: String { Self.shellQuoted(scriptURL.path) }

    var scriptText: String {
        """
        #!/bin/zsh -f
        # Mentra's Claude Code hook. Mentra writes this file and replaces any edits to it.
        # It hands each hook event to Mentra and always exits 0 at once, so it never holds up Claude Code.
        dir=\(Self.shellQuoted(directory.path))
        {
          kill -0 "$(<"$dir/mentra.pid")" || exit 0
          zmodload zsh/datetime
          printf -v stamp '%d%09d' $epochtime[1] $epochtime[2]
          tty=$(ps -o tty= -p $PPID)
          tty=${tty//[^A-Za-z0-9]/}
          app=${__CFBundleIdentifier//[^A-Za-z0-9.-]/}
          tmp=$(mktemp "$dir/events/.incoming.XXXXXX") || exit 0
          cat > "$tmp"
          mv -f "$tmp" "$dir/events/$stamp-$$_${tty}_$app.json"
          /usr/bin/notifyutil -z 0 -p \(Self.notificationName)
        } >/dev/null 2>&1
        exit 0

        """
    }

    @discardableResult
    func installScript() throws -> Bool {
        let text = Data(scriptText.utf8)
        let mode = (try? FileManager.default.attributesOfItem(atPath: scriptURL.path))?[.posixPermissions] as? Int
        guard (try? Data(contentsOf: scriptURL)) != text || mode != 0o755 else { return false }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try AgentFile.replace(scriptURL, with: text, permissions: 0o755)
        return true
    }

    func open(pid: Int32) throws {
        try FileManager.default.createDirectory(at: eventsURL, withIntermediateDirectories: true)
        let record = Data("\(pid)\n".utf8)
        if (try? Data(contentsOf: pidURL)) != record {
            try AgentFile.replace(pidURL, with: record, permissions: 0o644)
        }
    }

    func close() {
        try? FileManager.default.removeItem(at: pidURL)
        try? FileManager.default.removeItem(at: eventsURL)
    }

    func drain(now: Date, horizon: TimeInterval = AgentSession.workingTimeout) -> [AgentEvent] {
        let files = FileManager.default
        guard let names = try? files.contentsOfDirectory(atPath: eventsURL.path) else { return [] }
        var events: [AgentEvent] = []
        for name in names.sorted() {
            let url = eventsURL.appendingPathComponent(name)
            if name.hasPrefix(".") {
                let modified = (try? files.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
                if let modified, now.timeIntervalSince(modified) > Self.abandonedTempFileAge {
                    try? files.removeItem(at: url)
                }
                continue
            }
            defer { try? files.removeItem(at: url) }
            guard let stamp = AgentEventStamp(fileName: name),
                  now.timeIntervalSince(stamp.time) < horizon,
                  let payload = try? Data(contentsOf: url),
                  let event = AgentEvent(payload: payload, stamp: stamp)
            else { continue }
            events.append(event)
        }
        return events
    }

    static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

struct AgentEventStamp: Equatable {
    var time: Date
    var terminal: AgentTerminal

    init?(fileName: String) {
        guard fileName.hasSuffix(".json") else { return nil }
        let fields = fileName.dropLast(".json".count).split(separator: "_", omittingEmptySubsequences: false)
        guard fields.count == 3,
              let nanoseconds = fields[0].split(separator: "-").first.flatMap({ UInt64($0) })
        else { return nil }
        time = Date(timeIntervalSince1970: TimeInterval(nanoseconds) / 1_000_000_000)
        terminal = AgentTerminal(
            tty: fields[1].isEmpty ? nil : String(fields[1]),
            bundleID: fields[2].isEmpty ? nil : String(fields[2])
        )
    }
}

extension AgentEvent {
    static let messageLimit = 120

    init?(payload: Data, stamp: AgentEventStamp) {
        guard let json = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any],
              let event = (json["hook_event_name"] as? String).flatMap(ClaudeHookEvent.init(rawValue:)),
              let sessionID = json["session_id"] as? String, !sessionID.isEmpty
        else { return nil }
        let kind: Kind
        switch event {
        case .userPromptSubmit:
            kind = .promptSubmitted
        case .preToolUse:
            let input = json["tool_input"] as? [String: Any] ?? [:]
            kind = .toolStarted(ToolUse(
                name: json["tool_name"] as? String ?? "",
                filePath: (input["file_path"] ?? input["notebook_path"]) as? String,
                command: input["command"] as? String,
                description: input["description"] as? String
            ))
        case .postToolUse:
            kind = .toolFinished
        case .notification:
            let message = AgentText.firstLine(json["message"] as? String).map { AgentText.clip($0, to: Self.messageLimit) }
            kind = .notification(
                Self.notificationKind(type: json["notification_type"] as? String, message: message ?? ""),
                message: message ?? "Needs your attention"
            )
        case .preCompact:
            kind = .compactionStarted(manual: json["trigger"] as? String == "manual")
        case .sessionStart:
            kind = .sessionStarted(afterCompaction: json["source"] as? String == "compact")
        case .subagentStop:
            kind = .subagentStopped
        case .stop:
            kind = .stopped
        case .sessionEnd:
            kind = .sessionEnded
        }
        self.init(sessionID: sessionID, time: stamp.time, cwd: json["cwd"] as? String, terminal: stamp.terminal, kind: kind)
    }

    static func notificationKind(type: String?, message: String) -> NotificationKind {
        switch type {
        case "permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input":
            .request
        case "idle_prompt":
            .idle
        case nil where message.localizedCaseInsensitiveContains("permission"):
            .request
        case nil where message.localizedCaseInsensitiveContains("waiting for your input"):
            .idle
        default:
            .other
        }
    }
}

enum AgentFile {
    static func replace(_ url: URL, with data: Data, permissions: Int) throws {
        let temp = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: temp.path, contents: data, attributes: [.posixPermissions: permissions]) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
        }
        guard rename(temp.path, url.path) == 0 else {
            let code = POSIXErrorCode(rawValue: errno) ?? .EIO
            try? FileManager.default.removeItem(at: temp)
            throw POSIXError(code)
        }
    }
}
