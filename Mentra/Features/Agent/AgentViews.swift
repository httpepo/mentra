import SwiftUI

/// Placeholder: the Agent feature replaces this file.
struct AgentCompactView: View {
    let service: AgentService
    let metrics: NotchMetrics

    var body: some View {
        CompactWings(metrics: metrics) {
            Image(systemName: "sparkle").foregroundStyle(.orange)
        } trailing: {
            EmptyView()
        }
    }
}

struct AgentPage: View {
    let service: AgentService

    var body: some View {
        Text("No agents running").foregroundStyle(.white.opacity(0.6))
    }
}

struct AgentSettingsPane: View {
    let service: AgentService

    var body: some View {
        Form { Text("Agent settings will live here.") }.formStyle(.grouped)
    }
}
