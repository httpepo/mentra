import AppKit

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

    var repeatModes: [RepeatMode] {
        switch self {
        case .music: [.off, .all, .one]
        case .spotify: [.off, .all]
        }
    }
}

enum RepeatMode: String, Decodable, CaseIterable {
    case off, all, one

    func title(in player: ScriptablePlayer?) -> String {
        switch self {
        case .off: "Off"
        case .all: player == .spotify ? "On" : "All"
        case .one: "One"
        }
    }

    func next(among modes: [RepeatMode]) -> RepeatMode {
        guard let index = modes.firstIndex(of: self) else { return .off }
        return modes[(index + 1) % modes.count]
    }
}

struct PlayerModes: Equatable {
    var shuffle: Bool?
    var repeatMode: RepeatMode?
    var favorited: Bool?

    func offers(_ command: ModeCommand) -> Bool {
        switch command {
        case .shuffle: shuffle != nil
        case .repeatMode: repeatMode != nil
        case .favorite: favorited != nil
        }
    }

    func applying(_ command: ModeCommand) -> PlayerModes {
        var next = self
        switch command {
        case .shuffle(let isOn): next.shuffle = isOn
        case .repeatMode(let mode): next.repeatMode = mode
        case .favorite(let isOn): next.favorited = isOn
        }
        return next
    }

    func filled(from other: PlayerModes) -> PlayerModes {
        PlayerModes(shuffle: shuffle ?? other.shuffle, repeatMode: repeatMode ?? other.repeatMode,
                    favorited: favorited ?? other.favorited)
    }
}

enum ModeCommand: Equatable {
    case shuffle(Bool)
    case repeatMode(RepeatMode)
    case favorite(Bool)
}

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
                return PlayerModes(shuffle: result.atIndex(1)?.booleanValue ?? false,
                                   repeatMode: repeatMode, favorited: result.atIndex(3)?.booleanValue ?? false)
            }
        case .spotify:
            await run(player, "return {shuffling, repeating}") { result in
                guard result.numberOfItems == 2 else { return nil }
                return PlayerModes(shuffle: result.atIndex(1)?.booleanValue ?? false,
                                   repeatMode: result.atIndex(2)?.booleanValue == true ? .all : .off, favorited: nil)
            }
        }
    }

    static func perform(_ command: ModeCommand, on player: ScriptablePlayer) async {
        switch (player, command) {
        case (.music, .shuffle(let isOn)): await run(player, "set shuffle enabled to \(isOn)")
        case (.music, .repeatMode(let mode)): await run(player, "set song repeat to \(mode.rawValue)")
        case (.music, .favorite(let isOn)): await run(player, "set favorited of current track to \(isOn)")
        case (.spotify, .shuffle(let isOn)): await run(player, "set shuffling to \(isOn)")
        case (.spotify, .repeatMode(let mode)): await run(player, "set repeating to \(mode != .off)")
        case (.spotify, .favorite): break
        }
    }

    static func perform(_ command: MediaRemote.Command, on player: ScriptablePlayer) async {
        switch command {
        case .togglePlayPause: await run(player, "playpause")
        case .nextTrack: await run(player, "next track")
        case .previousTrack: await run(player, "previous track")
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
        #if DEBUG
        if HiddenCopy.isOn { return nil }
        #endif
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
