import AppKit

/// An app Mentra can drive through AppleScript, for what MediaRemote does not offer. The user picks one of them as
/// the default music app.
enum ScriptablePlayer: String, PrefValue, CaseIterable, Identifiable {
    case music = "com.apple.Music"
    case spotify = "com.spotify.client"
    var id: Self { self }

    var title: String {
        switch self {
        case .music: "Music"
        case .spotify: "Spotify"
        }
    }

    var isInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: rawValue) != nil
    }

    /// Spotify only turns repeat on and off, which Mentra reads as off and all.
    var repeatModes: [RepeatMode] {
        switch self {
        case .music: [.off, .all, .one]
        case .spotify: [.off, .all]
        }
    }
}

enum RepeatMode: String {
    case off, all, one

    /// The mode's name for `player`, whose repeat may be only on or off.
    func title(in player: ScriptablePlayer) -> String {
        switch self {
        case .off: "Off"
        case .all: player == .spotify ? "On" : "All"
        case .one: "One"
        }
    }
}

struct PlayerModes: Equatable {
    var player: ScriptablePlayer
    var shuffle: Bool
    var repeatMode: RepeatMode
    /// Nil for Spotify, whose AppleScript has no favorites.
    var favorited: Bool?
}

/// Reads and changes shuffle, repeat and favorite in Music and Spotify, and sends them transport commands by name.
/// Scripts run one at a time off the main thread, since the first one waits for the user to allow automation,
/// and only while the app runs, since addressing it would launch it.
enum PlayerScripting {
    private static let queue = DispatchQueue(label: "app.mentra.nowplaying.applescript")

    static func modes(of player: ScriptablePlayer) async -> PlayerModes? {
        switch player {
        case .music:
            await run(player, """
                set favoriteState to false
                try
                    set favoriteState to favorited of current track
                end try
                set repeatState to "off"
                if song repeat is all then set repeatState to "all"
                if song repeat is one then set repeatState to "one"
                return {shuffle enabled, repeatState, favoriteState}
                """) { result in
                guard result.numberOfItems == 3, let repeatMode = result.atIndex(2)?.stringValue.flatMap(RepeatMode.init) else { return nil }
                return PlayerModes(player: player, shuffle: result.atIndex(1)?.booleanValue ?? false,
                                   repeatMode: repeatMode, favorited: result.atIndex(3)?.booleanValue ?? false)
            }
        case .spotify:
            await run(player, "return {shuffling, repeating}") { result in
                guard result.numberOfItems == 2 else { return nil }
                return PlayerModes(player: player, shuffle: result.atIndex(1)?.booleanValue ?? false,
                                   repeatMode: result.atIndex(2)?.booleanValue == true ? .all : .off, favorited: nil)
            }
        }
    }

    static func toggleShuffle(of player: ScriptablePlayer) async {
        switch player {
        case .music: await run(player, "set shuffle enabled to not shuffle enabled")
        case .spotify: await run(player, "set shuffling to not shuffling")
        }
    }

    /// Music goes off, all, one; Spotify only turns repeat on and off.
    static func cycleRepeat(of player: ScriptablePlayer) async {
        switch player {
        case .music:
            await run(player, """
                if song repeat is off then
                    set song repeat to all
                else if song repeat is all then
                    set song repeat to one
                else
                    set song repeat to off
                end if
                """)
        case .spotify:
            await run(player, "set repeating to not repeating")
        }
    }

    static func toggleFavorite(of player: ScriptablePlayer) async {
        guard player == .music else { return }
        await run(player, "set favorited of current track to not (favorited of current track)")
    }

    static func setShuffle(_ isOn: Bool, of player: ScriptablePlayer) async {
        switch player {
        case .music: await run(player, "set shuffle enabled to \(isOn)")
        case .spotify: await run(player, "set shuffling to \(isOn)")
        }
    }

    /// Spotify has no repeat one, so `.one` turns its repeat on, as `.all` does.
    static func setRepeat(_ mode: RepeatMode, of player: ScriptablePlayer) async {
        switch player {
        case .music: await run(player, "set song repeat to \(mode.rawValue)")
        case .spotify: await run(player, "set repeating to \(mode != .off)")
        }
    }

    static func setFavorite(_ isOn: Bool, of player: ScriptablePlayer) async {
        guard player == .music else { return }
        await run(player, "set favorited of current track to \(isOn)")
    }

    static func perform(_ command: MediaRemote.Command, on player: ScriptablePlayer) async {
        switch command {
        case .togglePlayPause: await run(player, "playpause")
        case .nextTrack: await run(player, "next track")
        case .previousTrack: await run(player, "previous track")
        case .playItemInPlaybackQueue, .removeFromPlaybackQueue, .reorderPlaybackQueue:
            // Neither app's AppleScript reaches its queue.
            return
        }
    }

    /// Plays the song `count` places down the queue by skipping to it, a moment between skips so the app takes each
    /// one. Spotify's AppleScript cannot address its queue, so this is how a queued Spotify song plays.
    static func skipForward(_ count: Int, on player: ScriptablePlayer) async {
        for skip in 0..<count {
            if skip > 0 { try? await Task.sleep(for: .milliseconds(300)) }
            await run(player, "next track")
        }
    }

    static func seek(to position: TimeInterval, on player: ScriptablePlayer) async {
        await run(player, "set player position to \(String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), position))")
    }

    private static func run(_ player: ScriptablePlayer, _ body: String) async {
        let _: Bool? = await run(player, body) { _ in true }
    }

    private static func run<Value>(_ player: ScriptablePlayer, _ body: String,
                                   parse: @escaping (NSAppleEventDescriptor) -> Value?) async -> Value? {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: player.rawValue).isEmpty else { return nil }
        let source = "tell application id \"\(player.rawValue)\"\n\(body)\nend tell"
        return await withCheckedContinuation { continuation in
            queue.async {
                var error: NSDictionary?
                let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
                if let error { NSLog("Mentra: AppleScript for \(player.rawValue) failed: \(error)") }
                continuation.resume(returning: result.flatMap(parse))
            }
        }
    }
}
