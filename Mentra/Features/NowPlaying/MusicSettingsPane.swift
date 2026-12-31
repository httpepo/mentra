import SwiftUI

struct MusicSettingsPane: View {
    let service: NowPlayingService
    let lastFM: LastFMService
    @AppStorage(Prefs.musicSource) private var source: MusicSource
    @AppStorage(Prefs.collapseOnPause) private var collapse: PauseCollapse
    @AppStorage(Prefs.musicLeftButtons) private var leftButtons: LeftButtons
    @AppStorage(Prefs.defaultPlayer) private var defaultPlayer: ScriptablePlayer
    @AppStorage(Prefs.matchSongColor) private var matchSongColor: Bool
    @AppStorage(Prefs.showLyrics) private var showLyrics: Bool

    var body: some View {
        Form {
            Section {
                LabeledContent("Now Playing") {
                    Group {
                        if let track = service.playback.track {
                            Text(track.artist.isEmpty ? track.title : "\(track.title) – \(track.artist)")
                                .lineLimit(1)
                        } else {
                            Text("Nothing")
                        }
                    }
                    .foregroundStyle(SettingsPalette.note)
                }
                Picker("Source", selection: $source) {
                    ForEach(MusicSource.allCases) { Text($0.title).tag($0) }
                }
                Picker("Collapse on Pause", selection: $collapse) {
                    ForEach(PauseCollapse.allCases) { Text($0.title).tag($0) }
                }
            } footer: {
                Text("Automatic follows whichever app is playing. Spotify or Music ignores every other app.")
            }

            Section {
                Picker("Left Buttons", selection: $leftButtons) {
                    ForEach(LeftButtons.allCases) { Text($0.title).tag($0) }
                }
                Picker("Default Music App", selection: $defaultPlayer) {
                    ForEach(ScriptablePlayer.allCases) { Text($0.title).tag($0) }
                }
            } header: {
                Text("Controls")
            } footer: {
                Text("Shuffle and Repeat work with Music and Spotify. Favorite works with Music only. Right-click the left buttons for every option. Clicking the artwork opens the app that's playing. The default music app opens from Nothing Playing, or when Mentra can't tell which app is playing.")
            }

            PlayerShortcutsSettingsSection()

            Section {
                Toggle("Match Song Color", isOn: $matchSongColor)
                Toggle("Show Lyrics", isOn: $showLyrics)
            } header: {
                Text("Appearance")
            } footer: {
                Text("Match Song Color tints the level bars and the progress bar with a color from the artwork. Lyrics come from LRCLIB. To find them, Mentra sends the song's title, artist, album and length to lrclib.net.")
            }

            AnimatedArtworkSection(artwork: service.animatedArtwork)
            LastFMSettingsSection(service: lastFM)
        }
        .formStyle(.settings)
    }
}

private struct AnimatedArtworkSection: View {
    let artwork: AnimatedArtwork
    @AppStorage(Prefs.animatedArtwork) private var isOn: Bool
    @State private var draft = ""

    var body: some View {
        Section {
            Toggle("Animated Artwork", isOn: $isOn)
            LabeledContent("Apple Music") { PermissionControl(artwork: artwork) }
            LabeledContent("Status") { AccessStatus(access: artwork.access) }
            SecureField("Developer Token", text: $draft, prompt: Text("Paste a token"))
            if let problem = draftProblem {
                Text(problem).font(.caption).foregroundStyle(SettingsPalette.note)
            }
            HStack {
                Text(savedTokenSummary).foregroundStyle(SettingsPalette.note)
                Spacer()
                Button("Remove") { artwork.removeToken() }
                    .disabled(artwork.savedToken == nil)
                Button("Save") {
                    guard let token = usableDraft else { return }
                    artwork.saveToken(token)
                    draft = ""
                }
                .disabled(usableDraft == nil)
            }
        } header: {
            Text("Animated Artwork")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("When Apple Music has motion artwork for the album, the open island plays it instead of the still cover. Mentra gets it through MusicKit or through a developer token you make with your own MusicKit key. MusicKit needs Apple Music allowed above, and Mentra signed with a team whose App ID has the MusicKit App Service. Mentra sends the song's title and artist to Apple to find the motion artwork.")
                HStack(spacing: 12) {
                    Link("Setting Up MusicKit", destination: URL(string: "https://developer.apple.com/documentation/musickit/using-automatic-token-generation-for-apple-music-api")!)
                    Link("Making a Developer Token", destination: URL(string: "https://developer.apple.com/documentation/applemusicapi/generating-developer-tokens")!)
                }
                .settingsLinkStyle()
            }
        }
        .task { artwork.checkAccessIfNeeded() }
    }

    private var usableDraft: DeveloperToken? {
        DeveloperToken(draft).flatMap { $0.expires > .now ? $0 : nil }
    }

    private var draftProblem: String? {
        guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        guard let token = DeveloperToken(draft) else {
            return "This is not a developer token. Paste the whole JWT: three parts separated by dots, signed with ES256."
        }
        return token.expires > .now ? nil : "This token expired on \(token.expires.formatted(date: .abbreviated, time: .omitted))."
    }

    private var savedTokenSummary: String {
        guard let token = artwork.savedToken else { return "No token saved" }
        let date = token.expires.formatted(date: .abbreviated, time: .omitted)
        return token.expires > .now ? "Token saved, valid until \(date)" : "The saved token expired on \(date)"
    }
}

private struct PermissionControl: View {
    let artwork: AnimatedArtwork

    var body: some View {
        switch artwork.permission {
        case .notAsked:
            Button("Allow Apple Music…") { artwork.askForAppleMusic() }
        case .allowed:
            Label("Allowed", systemImage: "checkmark.circle.fill")
        case .denied:
            HStack {
                Text("Not Allowed").foregroundStyle(SettingsPalette.note)
                Button("Open Privacy Settings…") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Media")!)
                }
            }
        case .restricted:
            Text("Blocked on this Mac").foregroundStyle(SettingsPalette.note)
        }
    }
}

private struct AccessStatus: View {
    let access: AppleMusicAccess

    var body: some View {
        switch access {
        case .checking:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Checking…").foregroundStyle(SettingsPalette.note)
            }
        case .ready(.musicKit):
            Label("Working through MusicKit", systemImage: "checkmark.circle.fill")
        case .ready(.developerToken):
            Label("Working through your developer token", systemImage: "checkmark.circle.fill")
        case .notSetUp(let musicKitError):
            VStack(alignment: .trailing, spacing: 2) {
                Text("Not set up").foregroundStyle(SettingsPalette.note)
                Text("MusicKit: \(musicKitError)").font(.caption).foregroundStyle(SettingsPalette.note)
            }
        case .tokenExpired(let date):
            Label("The developer token expired on \(date.formatted(date: .abbreviated, time: .omitted))",
                  systemImage: "exclamationmark.triangle.fill")
        case .tokenRejected:
            Label("Apple Music rejected the developer token", systemImage: "exclamationmark.triangle.fill")
        case .unreachable:
            Label("Could not reach Apple Music to check the token", systemImage: "wifi.exclamationmark")
        }
    }
}
