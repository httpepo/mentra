import SwiftUI

struct MusicSettingsPane: View {
    let service: NowPlayingService
    @AppStorage(Prefs.musicSource) private var source: MusicSource
    @AppStorage(Prefs.collapseOnPause) private var collapse: PauseCollapse
    @AppStorage(Prefs.musicLeftButton) private var leftButton: LeftButton
    @AppStorage(Prefs.matchSongColor) private var matchSongColor: Bool
    @AppStorage(Prefs.showLyrics) private var showLyrics: Bool

    var body: some View {
        Form {
            Section {
                LabeledContent("Now Playing") {
                    if let track = service.playback.track {
                        Text(track.artist.isEmpty ? track.title : "\(track.title) – \(track.artist)")
                            .lineLimit(1)
                    } else {
                        Text("Nothing")
                    }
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
                Picker("Left Button", selection: $leftButton) {
                    ForEach(LeftButton.allCases) { Text($0.title).tag($0) }
                }
            } header: {
                Text("Controls")
            } footer: {
                Text("Shuffle and Repeat work with Music and Spotify. Favorite works with Music only.")
            }

            Section {
                Toggle("Match Song Color", isOn: $matchSongColor)
                Toggle("Show Lyrics", isOn: $showLyrics)
            } header: {
                Text("Appearance")
            } footer: {
                Text("Match Song Color tints the level bars and the progress bar with a color from the artwork. Lyrics come from LRCLIB. To find them, Mentra sends the song's title, artist, album and length to lrclib.net.")
            }
        }
        .formStyle(.grouped)
    }
}
