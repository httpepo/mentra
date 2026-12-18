import SwiftUI

/// Placeholder: the Now Playing feature replaces this file.
struct NowPlayingCompactView: View {
    let service: NowPlayingService
    let metrics: NotchMetrics

    var body: some View {
        CompactWings(metrics: metrics) {
            Image(systemName: "music.note").foregroundStyle(.white)
        } trailing: {
            EmptyView()
        }
    }
}

struct NowPlayingPage: View {
    let service: NowPlayingService

    var body: some View {
        Text("Nothing Playing").foregroundStyle(.white.opacity(0.6))
    }
}

struct MusicSettingsPane: View {
    let service: NowPlayingService

    var body: some View {
        Form { Text("Music settings will live here.") }.formStyle(.grouped)
    }
}
