import Foundation

/// The Claude Code hook events Mentra listens to, named as in hook payloads and settings.json.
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

    /// The matcher Mentra registers the event with: every tool for tool events, none (every occurrence) otherwise.
    var matcher: String? {
        switch self {
        case .preToolUse, .postToolUse: "*"
        default: nil
        }
    }
}

/// The hand-off from Claude Code to Mentra. For each event Claude Code runs the hook script, which drops the
/// payload into `events` and posts a Darwin notification; Mentra then drains the folder, oldest first.
/// The script delivers only while `mentra.pid` names a running process, so nothing piles up while Mentra is closed.
struct AgentInbox {
    /// The folder that holds the script, the events folder and the pid file.
    let directory: URL

    static let notificationName = "app.mentra.agent"
    static let scriptName = "mentra-agent-hook.sh"
    /// How long a temp file may sit before the drain treats it as left behind by a killed script.
    static let abandonedTempFileAge: TimeInterval = 60

    var scriptURL: URL { directory.appendingPathComponent(Self.scriptName) }
    var eventsURL: URL { directory.appendingPathComponent("events", isDirectory: true) }
    var pidURL: URL { directory.appendingPathComponent("mentra.pid") }

    /// The command Claude Code runs: the script's path, quoted for `sh -c`.
    var hookCommand: String { Self.shellQuoted(scriptURL.path) }

    /// Each event lands as `<nanoseconds>-<script pid>_<tty>_<bundle id>.json`, so names sort oldest first.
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

    /// Writes the script, executable, unless it is already in place with the same text. Returns whether it wrote.
    @discardableResult
    func installScript() throws -> Bool {
        let text = Data(scriptText.utf8)
        let mode = (try? FileManager.default.attributesOfItem(atPath: scriptURL.path))?[.posixPermissions] as? Int
        guard (try? Data(contentsOf: scriptURL)) != text || mode != 0o755 else { return false }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try AgentFile.replace(scriptURL, with: text, permissions: 0o755)
        return true
    }

    /// Points the script at `pid`: creates the events folder and records the pid, unless both are already there.
    func open(pid: Int32) throws {
        try FileManager.default.createDirectory(at: eventsURL, withIntermediateDirectories: true)
        let record = Data("\(pid)\n".utf8)
        if (try? Data(contentsOf: pidURL)) != record {
            try AgentFile.replace(pidURL, with: record, permissions: 0o644)
        }
    }

    /// Stops delivery and throws away events nobody will read.
    func close() {
        try? FileManager.default.removeItem(at: pidURL)
        try? FileManager.default.removeItem(at: eventsURL)
    }

    /// Reads and deletes every event file, oldest first. Files older than `horizon` are deleted unread, since no
    /// session they describe can still be listed. Files that do not parse are deleted too.
    func drain(now: Date, horizon: TimeInterval = AgentSession.workingTimeout) -> [AgentEvent] {
        let files = FileManager.default
        guard let names = try? files.contentsOfDirectory(atPath: eventsURL.path) else { return [] }
        var events: [AgentEvent] = []
        for name in names.sorted() {
            let url = eventsURL.appendingPathComponent(name)
            if name.hasPrefix(".") {
                // A temp file the script is still filling, or one a killed script left behind.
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

    /// Quotes `text` as one single-quoted shell word, whatever it contains.
    static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

/// What the hook script encodes in an event file's name: when the hook fired, and in which terminal.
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
    /// The longest notification message a session keeps.
    static let messageLimit = 120

    /// Parses one hook payload. Nil for events Mentra does not listen to, and for payloads without a session.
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

    /// Sorts a notification by its type. Claude Code versions that predate `notification_type` are judged by the message.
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

/// Replaces files in one step, so a reader sees the old contents or the new, never a partial write.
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
