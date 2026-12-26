import AppKit
import SwiftUI

private extension Color {
    /// The agent's warm orange.
    static let agent = Color(red: 0.97, green: 0.56, blue: 0.29)
}

private extension [LayerLoop] {
    static let breathe = [LayerLoop(keyPath: "transform.scale", values: [1, 1.2, 1], period: 3),
                          LayerLoop(keyPath: "opacity", values: [1, 0.3, 1], period: 3)]
    static let pulse = [LayerLoop(keyPath: "opacity", values: [1, 0.3, 1], period: 2)]
}

/// The compact island while an agent works: its glyph on the left, and on the right how long the turn has run,
/// or a raised hand when the agent is waiting on you.
struct AgentCompactView: View {
    let service: AgentService
    let metrics: NotchMetrics

    var body: some View {
        let lead = service.lead
        CompactWings(metrics: metrics) {
            AgentGlyph(isWorking: lead?.status == .working)
        } trailing: {
            switch lead?.phase {
            case .working(.needsYou(let message), _)?:
                NeedsYouMark(size: 13).contentShape(.rect).help(message)
            case .working(_, let since)?:
                Text(timerInterval: since...Date.distantFuture, countsDown: false)
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 4)
            default:
                EmptyView()
            }
        }
    }
}

/// The Agents page of the open island: one row per session. Clicking a row brings its terminal app forward.
struct AgentPage: View {
    let service: AgentService
    @AppStorage(Prefs.agentShowFinished) private var showFinished: Bool

    var body: some View {
        let sessions = service.sessions(includingResting: showFinished)
        if sessions.isEmpty {
            VStack(spacing: 6) {
                AgentGlyph(isWorking: false, size: 20)
                Text("No agents running")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                Text(service.isClaudeCodeEnabled
                     ? "Claude Code sessions show up here while they work."
                     : "Turn on Claude Code in Settings › Agents.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            // Two-line rows while they fit, then one-line rows, then the first few and a count of the rest.
            // A plain stack rather than a ScrollView, which is AppKit-backed and blank in ImageRenderer snapshots.
            ViewThatFits(in: .vertical) {
                rows(sessions, dense: false)
                rows(sessions, dense: true)
                rows(Array(sessions.prefix(4)), dense: true, more: sessions.count - 4)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private func rows(_ sessions: [AgentSession], dense: Bool, more: Int = 0) -> some View {
        VStack(spacing: 2) {
            ForEach(sessions) { session in
                AgentSessionRow(session: session, dense: dense) { service.bringToFront(session) }
            }
            if more > 0 {
                Text("+\(more) more")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 40)
            }
        }
    }
}

private struct AgentSessionRow: View {
    let session: AgentSession
    /// One line instead of two, when many sessions share the page.
    let dense: Bool
    let bringToFront: () -> Void
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 10) {
            indicator
                .frame(width: 20)
            if dense {
                HStack(spacing: 8) { project; label }
            } else {
                VStack(alignment: .leading, spacing: 2) { project; label }
            }
            Spacer(minLength: 8)
            elapsed
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.5))
        }
        .lineLimit(1)
        .padding(.horizontal, 10)
        .padding(.vertical, dense ? 4 : 5)
        .background(.white.opacity(isHovering ? 0.08 : 0), in: .rect(cornerRadius: 10))
        .contentShape(.rect)
        .onTapGesture(perform: bringToFront)
        .onHover { isHovering = $0 && appName != nil }
        .help(appName.map { "Bring \($0) to the front" } ?? "")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    /// The app the session was launched from, such as Terminal.
    private var appName: String? {
        session.terminal.bundleID
            .flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            .map { FileManager.default.displayName(atPath: $0.path) }
    }

    private var project: some View {
        Text(session.project)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
    }

    private var label: some View {
        Text(session.label)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(session.status == .needsYou ? Color.agent : .white.opacity(0.6))
    }

    @ViewBuilder private var indicator: some View {
        switch session.status {
        case .working:
            AgentGlyph(isWorking: true, size: 13)
        case .needsYou:
            NeedsYouMark(size: 13)
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.green)
        case .ready:
            Image(systemName: "circle.dotted")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.4))
        }
    }

    @ViewBuilder private var elapsed: some View {
        switch session.phase {
        case .working(_, let since):
            Text(timerInterval: since...Date.distantFuture, countsDown: false)
        case .done(duration: let duration?):
            Text(AgentSession.durationText(duration))
        case .done, .ready:
            EmptyView()
        }
    }
}

/// The agent's mark: an orange sparkle that breathes while the agent works.
private struct AgentGlyph: View {
    var isWorking: Bool
    var size: CGFloat = 14

    var body: some View {
        Image(systemName: "sparkle")
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(Color.agent)
            .loopedByWindowServer(isWorking ? .breathe : [])
    }
}

/// The "needs you" mark: a raised hand that pulses until the agent can go on.
private struct NeedsYouMark: View {
    var size: CGFloat

    var body: some View {
        Image(systemName: "hand.raised.fill")
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(Color.agent)
            .loopedByWindowServer(.pulse)
    }
}

struct AgentSettingsPane: View {
    let service: AgentService
    @AppStorage(Prefs.agentClaudeCode) private var claudeCode: Bool
    @AppStorage(Prefs.agentShowFinished) private var showFinished: Bool

    var body: some View {
        let status = service.hookStatus
        Form {
            Section {
                Toggle(isOn: Binding(get: { claudeCode && status != .claudeMissing }, set: { service.setClaudeCode($0) })) {
                    Text("Claude Code")
                    Text(status.summary)
                }
                .disabled(status == .claudeMissing)
                if status == .missing {
                    Button("Reinstall Hook") { service.setClaudeCode(true) }
                } else if status == .leftover {
                    Button("Remove Hook") { service.removeLeftoverHook() }
                }
            } footer: {
                Text("Turning Claude Code on adds Mentra's hook to ~/.claude/settings.json and saves the original file as settings.json.mentra-backup. Turning it off removes the hook again.")
            }

            Section {
                Toggle("Show Finished Sessions", isOn: $showFinished)
            } footer: {
                Text("Finished and idle sessions stay on the Agents page for 10 minutes.")
            }

            Section("Privacy") {
                Text("From Claude Code's hook events, Mentra uses only the session, its folder, and the tool or file in use. It never reads your terminal or your transcripts. Events stay on this Mac, and Mentra deletes each one as soon as it reads it.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { service.refreshHookStatus() }
    }
}

private extension ClaudeHookStatus {
    var summary: String {
        switch self {
        case .claudeMissing: "Claude Code isn't installed on this Mac: there is no ~/.claude folder."
        case .off: "Show what Claude Code is doing in the notch."
        case .installed: "Mentra's hook is installed in ~/.claude/settings.json."
        case .missing: "Mentra's hook is missing from ~/.claude/settings.json."
        case .leftover: "Mentra's hook is still in ~/.claude/settings.json."
        case .failed(let message): message
        }
    }
}
