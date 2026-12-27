import Foundation

enum MediaRemote {
    enum Command: UInt32 {
        case togglePlayPause = 2
        case nextTrack = 4
        case previousTrack = 5
    }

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

    enum Option: String {
        case contentItemID = "kMRMediaRemoteOptionContentItemID"
        case insertAfterContentItemID = "kMRMediaRemoteOptionInsertAfterContentItemID"
        case repeatMode = "kMRMediaRemoteOptionRepeatMode"
        case shuffleMode = "kMRMediaRemoteOptionShuffleMode"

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
