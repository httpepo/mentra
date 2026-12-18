import Foundation
import Observation

/// Placeholder: the Agent feature replaces this file.
@MainActor
@Observable
final class AgentService {
    /// Non-nil while an agent session should hold the compact island open.
    var activity: ActivityCandidate? { nil }
    /// True when there is at least one session worth listing on the Agents page.
    var hasSessions: Bool { false }

    func start() {}
}
