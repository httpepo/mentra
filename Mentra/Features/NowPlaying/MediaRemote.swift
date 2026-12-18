import Foundation

/// Sends commands to the system Now Playing app. Unlike reading the Now Playing state, this works from
/// Mentra's own process.
enum MediaRemote {
    enum Command: UInt32 {
        case togglePlayPause = 2
        case nextTrack = 4
        case previousTrack = 5
    }

    private typealias SendCommandFunction = @convention(c) (UInt32, CFDictionary?) -> Bool
    private typealias SetElapsedTimeFunction = @convention(c) (Double) -> Void

    private static let framework = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY)
    private static let sendCommand = framework.flatMap { dlsym($0, "MRMediaRemoteSendCommand") }
        .map { unsafeBitCast($0, to: SendCommandFunction.self) }
    private static let setElapsedTime = framework.flatMap { dlsym($0, "MRMediaRemoteSetElapsedTime") }
        .map { unsafeBitCast($0, to: SetElapsedTimeFunction.self) }

    static func send(_ command: Command) {
        _ = sendCommand?(command.rawValue, nil)
    }

    static func seek(to position: TimeInterval) {
        setElapsedTime?(position)
    }
}
