import Foundation

/// Sends commands to the system Now Playing app. Unlike reading the Now Playing state, this works from
/// Mentra's own process.
enum MediaRemote {
    /// A transport command, which every Now Playing app takes.
    enum Command: UInt32 {
        case togglePlayPause = 2
        case nextTrack = 4
        case previousTrack = 5
    }

    /// A queue command, which only an app that publishes its queue takes. `send(_:current:)` builds them.
    private enum QueueCommandCode: UInt32 {
        case removeFromPlaybackQueue = 129
        case reorderPlaybackQueue = 130
        case playItemInPlaybackQueue = 131
    }

    private enum ModeCommandCode: UInt32 {
        case changeRepeatMode = 25
        case changeShuffleMode = 26
    }

    private enum ShuffleModeCode: Int {
        case off = 1, albums, songs
    }

    private enum RepeatModeCode: Int {
        case off = 1, one, all
    }

    /// An option of a command, named by the string constant MediaRemote exports for it.
    enum Option: String {
        /// The queue item to play, remove or move.
        case contentItemID = "kMRMediaRemoteOptionContentItemID"
        /// The queue item that a moved item goes after.
        case insertAfterContentItemID = "kMRMediaRemoteOptionInsertAfterContentItemID"
        case repeatMode = "kMRMediaRemoteOptionRepeatMode"
        case shuffleMode = "kMRMediaRemoteOptionShuffleMode"

        /// The constant's value, or nil when this macOS does not export it.
        fileprivate var key: String? {
            MediaRemote.framework.flatMap { dlsym($0, rawValue) }.map { $0.load(as: CFString.self) as String }
        }
    }

    private typealias SendCommandFunction = @convention(c) (UInt32, CFDictionary?) -> Bool
    private typealias SetElapsedTimeFunction = @convention(c) (Double) -> Void

    private static let framework = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY)
    private static let sendCommand = framework.flatMap { dlsym($0, "MRMediaRemoteSendCommand") }
        .map { unsafeBitCast($0, to: SendCommandFunction.self) }
    private static let setElapsedTime = framework.flatMap { dlsym($0, "MRMediaRemoteSetElapsedTime") }
        .map { unsafeBitCast($0, to: SetElapsedTimeFunction.self) }

    static func send(_ command: Command) {
        _ = send(command.rawValue)
    }

    /// Returns false when this macOS lacks the function or a key of `options`, so nothing was sent.
    private static func send(_ code: UInt32, options: [Option: Any] = [:]) -> Bool {
        var dictionary: [String: Any] = [:]
        for (option, value) in options {
            guard let key = option.key else { return false }
            dictionary[key] = value
        }
        guard let sendCommand else { return false }
        _ = sendCommand(code, dictionary.isEmpty ? nil : dictionary as CFDictionary)
        return true
    }

    /// Asks the Now Playing app to play, remove or move a song in its queue. A move to the top of Up Next goes
    /// after `current`, the playing song's item. Returns false when nothing was sent.
    @discardableResult
    static func send(_ command: QueueCommand, current: QueueItemID?) -> Bool {
        switch command {
        case .play(let item):
            return send(QueueCommandCode.playItemInPlaybackQueue.rawValue, options: [.contentItemID: item.raw])
        case .remove(let item):
            return send(QueueCommandCode.removeFromPlaybackQueue.rawValue, options: [.contentItemID: item.raw])
        case .move(let item, let after):
            guard let anchor = after ?? current else { return false }
            return send(QueueCommandCode.reorderPlaybackQueue.rawValue,
                        options: [.contentItemID: item.raw, .insertAfterContentItemID: anchor.raw])
        }
    }

    static func send(_ command: ModeCommand) -> Bool {
        switch command {
        case .shuffle(let isOn):
            let mode: ShuffleModeCode = isOn ? .songs : .off
            return send(ModeCommandCode.changeShuffleMode.rawValue, options: [.shuffleMode: mode.rawValue])
        case .repeatMode(let repeatMode):
            let mode: RepeatModeCode = switch repeatMode {
            case .off: .off
            case .one: .one
            case .all: .all
            }
            return send(ModeCommandCode.changeRepeatMode.rawValue, options: [.repeatMode: mode.rawValue])
        case .favorite:
            return false
        }
    }

    static func seek(to position: TimeInterval) {
        setElapsedTime?(position)
    }
}
