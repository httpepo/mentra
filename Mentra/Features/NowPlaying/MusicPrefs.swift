import Foundation

/// Which app the island follows.
enum MusicSource: String, PrefValue, CaseIterable, Identifiable {
    case auto, spotify, music
    var id: Self { self }

    var title: String {
        switch self {
        case .auto: "Automatic"
        case .spotify: "Spotify"
        case .music: "Music"
        }
    }

    /// The one app this source follows, or nil for whichever app is playing.
    var bundleID: String? {
        switch self {
        case .auto: nil
        case .spotify: ScriptablePlayer.spotify.rawValue
        case .music: ScriptablePlayer.music.rawValue
        }
    }

    func accepts(_ track: Track) -> Bool {
        bundleID.map { $0 == track.bundleID } ?? true
    }

    /// Reports from other apps are ignored. A report that nothing is playing always counts.
    func accepts(_ report: Report) -> Bool {
        report.track.map(accepts) ?? true
    }
}

/// How long a paused song keeps the compact island open.
enum PauseCollapse: String, PrefValue, CaseIterable, Identifiable {
    case instant, thirtySeconds, oneMinute, fiveMinutes, never
    var id: Self { self }

    var title: String {
        switch self {
        case .instant: "Instantly"
        case .thirtySeconds: "After 30 Seconds"
        case .oneMinute: "After 1 Minute"
        case .fiveMinutes: "After 5 Minutes"
        case .never: "Never"
        }
    }

    /// Nil keeps the island open until playback changes.
    var linger: TimeInterval? {
        switch self {
        case .instant: 0
        case .thirtySeconds: 30
        case .oneMinute: 60
        case .fiveMinutes: 300
        case .never: nil
        }
    }
}

/// The control left of the transport buttons in the expanded island.
enum LeftButton: String, PrefValue, CaseIterable, Identifiable {
    case heart, shuffle, repeatMode = "repeat", hidden = "none"
    var id: Self { self }

    var title: String {
        switch self {
        case .heart: "Favorite"
        case .shuffle: "Shuffle"
        case .repeatMode: "Repeat"
        case .hidden: "None"
        }
    }
}

extension Prefs {
    static let musicSource = PrefKey("music.source", MusicSource.auto)
    static let collapseOnPause = PrefKey("music.collapseOnPause", PauseCollapse.thirtySeconds)
    static let musicLeftButton = PrefKey("music.leftButton", LeftButton.shuffle)
    /// The app the island opens when it cannot tell which app plays, and from Nothing Playing.
    static let defaultPlayer = PrefKey("music.defaultPlayer", ScriptablePlayer.music)
    static let matchSongColor = PrefKey("music.matchSongColor", true)
    static let showLyrics = PrefKey("music.showLyrics", true)
    static let animatedArtwork = PrefKey("music.animatedArtwork", true)
    /// The Client ID of the user's own Spotify app. Not a secret: PKCE needs no client secret.
    static let spotifyClientID = PrefKey("music.spotify.clientID", "")
}
