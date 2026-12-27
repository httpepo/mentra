import Foundation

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

    func accepts(_ report: Report) -> Bool {
        report.track.map(accepts) ?? true
    }
}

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

enum LeftButtons: String, PrefValue, CaseIterable, Identifiable {
    case shuffleAndRepeat = "shuffle", favoriteAndRepeat = "heart", repeatOnly = "repeat", hidden = "none"
    var id: Self { self }

    var title: String {
        switch self {
        case .shuffleAndRepeat: "Shuffle and Repeat"
        case .favoriteAndRepeat: "Favorite and Repeat"
        case .repeatOnly: "Repeat"
        case .hidden: "None"
        }
    }
}

extension Prefs {
    static let musicSource = PrefKey("music.source", MusicSource.auto)
    static let collapseOnPause = PrefKey("music.collapseOnPause", PauseCollapse.thirtySeconds)
    static let musicLeftButtons = PrefKey("music.leftButton", LeftButtons.shuffleAndRepeat)
    static let defaultPlayer = PrefKey("music.defaultPlayer", ScriptablePlayer.music)
    static let matchSongColor = PrefKey("music.matchSongColor", true)
    static let showLyrics = PrefKey("music.showLyrics", true)
    static let animatedArtwork = PrefKey("music.animatedArtwork", true)
}
