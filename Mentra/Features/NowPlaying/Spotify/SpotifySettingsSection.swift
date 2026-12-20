import AppKit
import SwiftUI

/// Connects the user's Spotify account through their own Spotify app, so the island can show Spotify's queue.
struct SpotifySettingsSection: View {
    let connection: SpotifyConnection
    @AppStorage(Prefs.spotifyClientID) private var clientID: String

    var body: some View {
        Section {
            TextField("Client ID", text: $clientID, prompt: Text("Paste your app's Client ID"))
                .disabled(!canEditClientID)
            if let problem = clientIDProblem {
                Text(problem).font(.caption).foregroundStyle(.secondary)
            }
            LabeledContent("Redirect URI") {
                HStack(spacing: 8) {
                    Text(SpotifyAuth.redirectURI).textSelection(.enabled)
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(SpotifyAuth.redirectURI, forType: .string)
                    }
                }
            }
            LabeledContent("Status") { ConnectionStatus(state: connection.state) }
            HStack {
                Spacer()
                switch connection.state {
                case .unread, .notConnected:
                    Button("Connect…") {
                        if let id = SpotifyClientID(clientID) { connection.connect(clientID: id) }
                    }
                    .disabled(connection.state == .unread || SpotifyClientID(clientID) == nil)
                case .connecting:
                    Button("Cancel") { connection.cancelConnecting() }
                case .connected:
                    Button("Disconnect") { connection.disconnect() }
                }
            }
        } header: {
            Text("Spotify Queue")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Spotify shares no queue with macOS, so Mentra reads it through the Spotify Web API, with an app you create. The Web API needs Spotify Premium.")
                Text("1. In the Spotify Developer Dashboard, click Create app. If the form asks which APIs you use, choose Web API.\n2. Add the redirect URI above to the app's Redirect URIs, then save.\n3. Paste the app's Client ID above, not its Client Secret, and click Connect.")
                Text("Mentra reads your queue and what plays. To play a queued song, Mentra skips to it in the Spotify app.")
                Link("Spotify Developer Dashboard", destination: URL(string: "https://developer.spotify.com/dashboard")!)
            }
        }
        .task { await connection.loadIfNeeded() }
    }

    /// The Client ID belongs to the tokens once connected, so it changes only through Disconnect.
    private var canEditClientID: Bool {
        switch connection.state {
        case .unread, .notConnected: true
        case .connecting, .connected: false
        }
    }

    private var clientIDProblem: String? {
        guard !clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, SpotifyClientID(clientID) == nil else { return nil }
        return "A Client ID has only letters and digits. Copy it from your app's page in the dashboard."
    }
}

/// The connection's state, with the reason when something failed.
private struct ConnectionStatus: View {
    let state: SpotifyConnection.State

    var body: some View {
        switch state {
        case .unread:
            ProgressView().controlSize(.small)
        case .notConnected(let problem):
            VStack(alignment: .trailing, spacing: 2) {
                Text("Not connected")
                if let problem { caption(problem.explanation) }
            }
        case .connecting:
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Waiting for your browser…")
                }
                caption("If Spotify shows INVALID_CLIENT, check the Client ID and the redirect URI.")
            }
        case .connected(_, let problem):
            VStack(alignment: .trailing, spacing: 2) {
                Label("Connected", systemImage: problem == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                if let problem { caption(problem.explanation) }
            }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
    }
}

private extension SpotifyProblem {
    var explanation: String {
        switch self {
        case .portBusy:
            "Another app uses port \(SpotifyAuth.port), which the redirect URI needs. Quit that app, then connect again."
        case .cannotListen(let reason):
            "Mentra could not listen for Spotify's answer: \(reason)"
        case .timedOut:
            "Spotify did not send the browser back to Mentra within \(Int(SpotifyAuth.timeout / 60)) minutes."
        case .authorization("access_denied"):
            "You declined on Spotify's page."
        case .authorization(let error):
            "Spotify's page answered \(error)."
        case .unknownClient:
            "Spotify knows no app with this Client ID. Copy it again from the dashboard."
        case .grantRejected:
            "Spotify no longer accepts Mentra's sign-in, for example because its access was removed. Connect again."
        case .refused(403, let message):
            Self.join("Spotify refused to share the queue. The account that owns the app needs Premium, and any other account must be added under User Management.", message)
        case .refused(let status, let message):
            Self.join("Spotify refused the request with status \(status).", message)
        case .rateLimited(let seconds):
            "Spotify asked Mentra to wait \(Int(seconds.rounded(.up))) seconds before it reads the queue again."
        case .unavailable:
            "Mentra could not reach Spotify. It tries again when the song changes."
        case .unreadable:
            "Spotify sent an answer Mentra cannot read."
        }
    }

    private static func join(_ explanation: String, _ message: String?) -> String {
        message.map { "\(explanation) Spotify said: \($0)" } ?? explanation
    }
}
