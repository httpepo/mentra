import Foundation
import notify

@MainActor
final class FakeClaude {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("agent-test-\(UUID().uuidString)")
    private var openSessions: URL { folder.appendingPathComponent("claude/sessions") }
    private let mentra: AgentService

    init() throws {
        mentra = AgentService(inbox: AgentInbox(directory: folder.appendingPathComponent("inbox")),
                              settings: ClaudeSettings(directory: folder.appendingPathComponent("claude")))
        try FileManager.default.createDirectory(at: openSessions, withIntermediateDirectories: true)
        mentra.start()
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    var rows: [String] { mentra.sessions(includingResting: true).map(\.title).sorted() }

    func lists(_ session: String, as name: String, from source: String? = "user") throws {
        var entry = ["sessionId": session, "name": name, "kind": "interactive"]
        entry["nameSource"] = source
        try JSONSerialization.data(withJSONObject: entry).write(to: openSessions.appendingPathComponent("\(session).json"))
    }

    func closes(_ session: String) throws {
        try FileManager.default.removeItem(at: openSessions.appendingPathComponent("\(session).json"))
    }

    func sendsPrompt(from session: String, in cwd: String) async throws {
        let hook = Process(), input = Pipe()
        hook.executableURL = folder.appendingPathComponent("inbox/\(AgentInbox.scriptName)")
        hook.standardInput = input
        try hook.run()
        let event = ["hook_event_name": "UserPromptSubmit", "session_id": session, "cwd": cwd, "prompt": "Say ok"]
        try input.fileHandleForWriting.write(contentsOf: JSONSerialization.data(withJSONObject: event))
        try input.fileHandleForWriting.close()
        let before = rows.count
        for _ in 0..<100 where rows.count == before { try await Task.sleep(for: .milliseconds(20)) }
    }

    func letsMentraLookAgain() async throws {
        notify_post(AgentInbox.notificationName)
        try await Task.sleep(for: .milliseconds(100))
    }
}

let worktree = "/Users/someone/Code/shop/.claude/worktrees/epic-mclaren-070985"

let expectations: [(claim: String, check: @MainActor (FakeClaude) async throws -> [(what: String, rows: [String], expected: [String])])] = [
    ("A session shows the name that it has in Claude", { claude in
        try claude.lists("one", as: "Fix the login page")
        try await claude.sendsPrompt(from: "one", in: worktree)
        return [("its name", claude.rows, ["Fix the login page"])]
    }),
    ("A session that gets its name after the first message shows it without another message", { claude in
        try claude.lists("one", as: "epic-mclaren-070985-4e", from: "derived")
        try await claude.sendsPrompt(from: "one", in: worktree)
        try claude.lists("one", as: "Fix the login page")
        try await claude.letsMentraLookAgain()
        return [("its new name", claude.rows, ["Fix the login page"])]
    }),
    ("A session without a name in a worktree shows the project, not the random folder", { claude in
        try claude.lists("one", as: "epic-mclaren-070985-4e", from: "derived")
        try await claude.sendsPrompt(from: "one", in: worktree + "/Sources")
        return [("the project", claude.rows, ["shop"])]
    }),
    ("A session without a name outside a worktree shows its folder", { claude in
        try await claude.sendsPrompt(from: "one", in: "/Users/someone/Code/shop")
        return [("the folder", claude.rows, ["shop"])]
    }),
    ("Each session shows its own name", { claude in
        try claude.lists("one", as: "Fix the login page")
        try claude.lists("two", as: "Write the release notes", from: nil)
        try await claude.sendsPrompt(from: "one", in: worktree)
        try await claude.sendsPrompt(from: "two", in: worktree)
        return [("both names", claude.rows, ["Fix the login page", "Write the release notes"])]
    }),
    ("A finished session keeps its name after Claude takes it off the list", { claude in
        try claude.lists("one", as: "Fix the login page")
        try await claude.sendsPrompt(from: "one", in: worktree)
        try claude.closes("one")
        try await claude.letsMentraLookAgain()
        return [("its name", claude.rows, ["Fix the login page"])]
    }),
]

UserDefaults.standard.setVolatileDomain([Prefs.agentClaudeCode.name: true], forName: UserDefaults.argumentDomain)
var failures = 0
for (index, expectation) in expectations.enumerated() {
    let problems = try await expectation.check(FakeClaude()).filter { $0.rows != $0.expected }
    print("\(problems.isEmpty ? "pass" : "FAIL")  \(index + 1). \(expectation.claim)")
    for problem in problems { print("        \(problem.what): expected \(problem.expected), the page shows \(problem.rows)") }
    if !problems.isEmpty { failures += 1 }
}
print("\(expectations.count - failures) of \(expectations.count) expectations hold")
exit(failures == 0 ? 0 : 1)
