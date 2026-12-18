import Foundation

/// Mentra's hook entries in Claude Code's user settings, `<directory>/settings.json`.
/// Every change keeps the file's other keys and hooks, never adds a second Mentra entry, saves the file as it was
/// before Mentra's first change to `settings.json.mentra-backup`, and replaces the file in one step.
struct ClaudeSettings {
    /// Claude Code's configuration folder, ~/.claude.
    let directory: URL

    enum Coverage: Equatable {
        case none, partial, complete
    }

    var fileURL: URL { directory.appendingPathComponent("settings.json") }
    var backupURL: URL { directory.appendingPathComponent("settings.json.mentra-backup") }

    /// Claude Code keeps its settings in ~/.claude, so without that folder there is nothing to hook into.
    var isClaudeInstalled: Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    func coverage() throws -> Coverage {
        try Self.coverage(of: read())
    }

    /// Adds Mentra's hook, running `command`, to every event it listens to. Returns whether the file changed.
    @discardableResult
    func install(command: String) throws -> Bool {
        try update { try Self.installing(command, in: $0) }
    }

    /// Removes Mentra's hook entries and nothing else. Returns whether the file changed.
    @discardableResult
    func uninstall() throws -> Bool {
        try update(Self.uninstalling)
    }

    private func read() throws -> [String: Any] {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return [:]
        }
        if data.allSatisfy({ [0x20, 0x09, 0x0A, 0x0D].contains($0) }) { return [:] }
        guard let settings = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw ClaudeSettingsError.notJSON
        }
        return settings
    }

    private func update(_ change: ([String: Any]) throws -> [String: Any]) throws -> Bool {
        let current = try read()
        let next = try change(current)
        guard !NSDictionary(dictionary: current).isEqual(to: next) else { return false }
        try backUpOnce()
        let text = try Self.render(next) + "\n"
        // Write through a symlinked settings.json (dotfile setups) instead of replacing the link.
        let target = fileURL.resolvingSymlinksInPath()
        let permissions = (try? FileManager.default.attributesOfItem(atPath: target.path))?[.posixPermissions] as? Int
        try AgentFile.replace(target, with: Data(text.utf8), permissions: permissions ?? 0o644)
        return true
    }

    /// JSON laid out as Claude Code writes settings.json (two-space indent, `"key": value`), keys sorted.
    static func render(_ value: Any, indent: String = "") throws -> String {
        let inner = indent + "  "
        if let object = value as? [String: Any] {
            if object.isEmpty { return "{}" }
            let members = try object.sorted { $0.key < $1.key }.map { key, member in
                try inner + scalar(key) + ": " + render(member, indent: inner)
            }
            return "{\n" + members.joined(separator: ",\n") + "\n" + indent + "}"
        }
        if let array = value as? [Any] {
            if array.isEmpty { return "[]" }
            let items = try array.map { try inner + render($0, indent: inner) }
            return "[\n" + items.joined(separator: ",\n") + "\n" + indent + "]"
        }
        return try scalar(value)
    }

    private static func scalar(_ value: Any) throws -> String {
        // JSONSerialization writes 0.1 as 0.10000000000000001; Swift writes the shortest form that reads back the same.
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(), CFNumberIsFloatType(number) {
            return "\(number.doubleValue)"
        }
        let data = try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    /// Saves the file as it was before Mentra first changed it. Later changes never touch the backup.
    private func backUpOnce() throws {
        guard !FileManager.default.fileExists(atPath: backupURL.path) else { return }
        let original = (try? Data(contentsOf: fileURL)) ?? Data("{}\n".utf8)
        try AgentFile.replace(backupURL, with: original, permissions: 0o600)
    }
}

extension ClaudeSettings {
    /// Whether a hook handler is Mentra's: a command that runs Mentra's hook script, wherever the script lives.
    static func isMentraHandler(_ handler: Any) -> Bool {
        ((handler as? [String: Any])?["command"] as? String)?.contains(AgentInbox.scriptName) == true
    }

    /// `settings` with exactly one Mentra handler, running `command`, under each event Mentra listens to.
    /// An existing Mentra handler keeps its place and gets the current command; extra copies go.
    static func installing(_ command: String, in settings: [String: Any]) throws -> [String: Any] {
        var hooks = try object(settings["hooks"], at: "hooks")
        for event in ClaudeHookEvent.allCases {
            var found = false
            var groups: [Any] = []
            for group in try array(hooks[event.rawValue], at: "hooks.\(event.rawValue)") {
                guard var entry = group as? [String: Any], let handlers = entry["hooks"] as? [Any] else {
                    groups.append(group)
                    continue
                }
                var kept: [Any] = []
                for handler in handlers {
                    guard isMentraHandler(handler), var mine = handler as? [String: Any] else {
                        kept.append(handler)
                        continue
                    }
                    if found { continue }
                    found = true
                    mine["type"] = "command"
                    mine["command"] = command
                    kept.append(mine)
                }
                if kept.isEmpty, !handlers.isEmpty { continue }
                entry["hooks"] = kept
                groups.append(entry)
            }
            if !found {
                var group: [String: Any] = ["hooks": [["type": "command", "command": command]]]
                if let matcher = event.matcher { group["matcher"] = matcher }
                groups.append(group)
            }
            hooks[event.rawValue] = groups
        }
        var settings = settings
        settings["hooks"] = hooks
        return settings
    }

    /// `settings` without Mentra's handlers. Groups and events that only held them go too; everything else stays.
    static func uninstalling(_ settings: [String: Any]) throws -> [String: Any] {
        var hooks = try object(settings["hooks"], at: "hooks")
        var changed = false
        for (event, value) in hooks {
            guard let groups = value as? [Any] else { continue }
            var kept: [Any] = []
            for group in groups {
                guard var entry = group as? [String: Any], let handlers = entry["hooks"] as? [Any] else {
                    kept.append(group)
                    continue
                }
                let others = handlers.filter { !isMentraHandler($0) }
                guard others.count < handlers.count else {
                    kept.append(group)
                    continue
                }
                changed = true
                guard !others.isEmpty else { continue }
                entry["hooks"] = others
                kept.append(entry)
            }
            if kept.isEmpty, !groups.isEmpty {
                hooks.removeValue(forKey: event)
            } else {
                hooks[event] = kept
            }
        }
        guard changed else { return settings }
        var settings = settings
        if hooks.isEmpty {
            settings.removeValue(forKey: "hooks")
        } else {
            settings["hooks"] = hooks
        }
        return settings
    }

    static func coverage(of settings: [String: Any]) throws -> Coverage {
        let hooks = try object(settings["hooks"], at: "hooks")
        let covered = ClaudeHookEvent.allCases.filter { event in
            (hooks[event.rawValue] as? [Any] ?? []).contains { group in
                ((group as? [String: Any])?["hooks"] as? [Any] ?? []).contains(where: isMentraHandler)
            }
        }
        if covered.isEmpty { return .none }
        return covered.count == ClaudeHookEvent.allCases.count ? .complete : .partial
    }

    private static func object(_ value: Any?, at path: String) throws -> [String: Any] {
        guard let value, !(value is NSNull) else { return [:] }
        guard let object = value as? [String: Any] else { throw ClaudeSettingsError.unexpected(path) }
        return object
    }

    private static func array(_ value: Any?, at path: String) throws -> [Any] {
        guard let value, !(value is NSNull) else { return [] }
        guard let array = value as? [Any] else { throw ClaudeSettingsError.unexpected(path) }
        return array
    }
}

enum ClaudeSettingsError: LocalizedError, Equatable {
    case notJSON
    /// A value Mentra would edit, such as `hooks`, has a shape Claude Code does not use.
    case unexpected(String)

    var errorDescription: String? {
        switch self {
        case .notJSON: "settings.json isn't valid JSON, so Mentra left it alone."
        case .unexpected(let path): "settings.json has an unexpected “\(path)” value, so Mentra left it alone."
        }
    }
}

/// What the Agents pane says about Mentra's Claude Code hook.
enum ClaudeHookStatus: Equatable {
    /// There is no ~/.claude folder.
    case claudeMissing
    case off
    case installed
    /// Turned on, but some of Mentra's entries are gone from settings.json.
    case missing
    /// Turned off, but Mentra's entries are still in settings.json.
    case leftover
    case failed(String)

    init(claudeInstalled: Bool, enabled: Bool, coverage: Result<ClaudeSettings.Coverage, Error>) {
        guard claudeInstalled else {
            self = .claudeMissing
            return
        }
        switch coverage {
        case .failure(let error): self = .failed(error.localizedDescription)
        case .success(.complete): self = enabled ? .installed : .leftover
        case .success(.partial): self = enabled ? .missing : .leftover
        case .success(.none): self = enabled ? .missing : .off
        }
    }
}
