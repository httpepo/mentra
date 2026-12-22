import SwiftUI

/// Connects a Last.fm account and chooses which apps scrobble to it.
struct LastFMSettingsSection: View {
    let service: LastFMService
    @AppStorage(Prefs.lastFMAPIKey) private var apiKey: String
    @AppStorage(Prefs.lastFMScrobbleFrom) private var source: ScrobbleSource
    /// The pasted shared secret, until connecting hands it to the service, which keeps it in the keychain.
    @State private var secret = ""

    var body: some View {
        Section {
            LabeledContent("Status") { LastFMStatus(connection: service.connection, pending: service.pending.count) }
            switch service.connection {
            case .notConnected, .failed:
                TextField("API Key", text: $apiKey, prompt: Text("Paste the API key"))
                SecureField("Shared Secret", text: $secret, prompt: Text("Paste the shared secret"))
                if let problem {
                    Text(problem).font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Spacer()
                    Button("Connect…") {
                        if let app { service.connect(app) }
                    }
                    .disabled(app == nil)
                }
            case .connecting, .waitingForApproval:
                HStack {
                    Spacer()
                    if case .waitingForApproval(let page) = service.connection {
                        Button("Open Last.fm Again") { NSWorkspace.shared.open(page) }
                    }
                    Button("Cancel") { service.cancelConnecting() }
                }
            case .connected:
                HStack {
                    Spacer()
                    Button("Disconnect") { service.disconnect() }
                }
            }
            Picker("Scrobble From", selection: $source) {
                ForEach(ScrobbleSource.allCases) { Text($0.title).tag($0) }
            }
        } header: {
            Text("Last.fm")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Mentra sends Last.fm the title, artist, album and length of each song you play from the apps above, and the time you played it. Connecting needs the API key and shared secret of your own Last.fm API account. Spotify can scrobble to Last.fm by itself, so choosing Spotify here may count its songs twice.")
                Link("Create a Last.fm API Account", destination: LastFMAPI.accountPage)
            }
        }
        .onChange(of: service.connection) { _, connection in
            if case .connected = connection { secret = "" }
        }
    }

    private var app: LastFMApp? {
        LastFMApp(key: apiKey, secret: secret)
    }

    /// What is wrong with what was pasted, once something was.
    private var problem: String? {
        if !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, LastFMApp.key(apiKey) == nil {
            return "An API key is 32 letters and digits. Copy it from your Last.fm API account."
        }
        if !secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, LastFMApp.secret(secret) == nil {
            return "A shared secret has no spaces. Copy it from your Last.fm API account."
        }
        return nil
    }
}

/// The connection in a line, and the scrobbles waiting to be sent, if any.
private struct LastFMStatus: View {
    let connection: LastFMConnection
    let pending: Int

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            switch connection {
            case .notConnected:
                Text("Not connected")
            case .connecting:
                progress("Contacting Last.fm…")
            case .waitingForApproval:
                progress("Approve the connection in your browser…")
            case .connected(let account):
                Label("Connected as \(account.session.name)", systemImage: "checkmark.circle.fill")
            case .failed(let reason):
                Label(reason, systemImage: "exclamationmark.triangle.fill")
                    .multilineTextAlignment(.trailing)
            }
            if pending > 0 {
                Text(pending == 1 ? "1 scrobble waiting to be sent" : "\(pending) scrobbles waiting to be sent")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func progress(_ text: String) -> some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.small)
            Text(text)
        }
    }
}
