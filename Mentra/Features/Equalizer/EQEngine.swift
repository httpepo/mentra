import CoreAudio
import Foundation

/// Whether macOS lets Mentra capture other apps' audio.
enum CapturePermission: Equatable {
    case authorized
    case denied
    /// The user has not answered the prompt yet.
    case undetermined
    /// macOS did not say. The check is private API, which a later macOS may remove.
    case unknown
}

/// The app whose sound the engine processes.
struct EQTarget: Hashable {
    let bundleID: String
    let name: String
}

/// The app Now Playing reports, while it plays or shortly after it paused.
struct PlayingApp: Equatable {
    let target: EQTarget
    /// Nil while it plays.
    let pausedSince: Date?

    /// Playing, or paused for less than the grace period.
    func isAudible(at now: Date) -> Bool {
        pausedSince.map { now < $0 + EngineGoal.pauseGrace } ?? true
    }
}

/// The system's default output device, as the engine plays through it.
struct EQOutput: Equatable {
    let id: AudioDeviceID
    let uid: String
    let name: String
    let transport: UInt32
    /// Aggregate and multi-output devices cannot be the main device of another aggregate device.
    let isAggregate: Bool
    let sampleRate: Double
    /// The output channels, counted across buffers, that carry left and right. Equal on a mono device.
    let left: Int
    let right: Int
    /// The device's own input buffers. In the aggregate device they come before the tap's.
    let inputBufferCount: Int

    /// Bluetooth and AirPlay devices run on their own clocks, so the tap is drift-compensated against them.
    var needsDriftCompensation: Bool {
        [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE,
         kAudioDeviceTransportTypeAirPlay].contains(transport)
    }
}

/// Why the engine is on but not processing.
enum ParkReason: Equatable {
    case nothingPlaying
    case asleep
    case noOutput
    case aggregateOutput(device: String)
    case silentApp(name: String)
}

/// The engine's whole lifecycle, as the settings pane shows it.
enum EngineState: Equatable {
    case off
    case needsPermission(CapturePermission)
    case starting(EQTarget)
    case running(EQTarget)
    case parked(ParkReason)
    case failed(String)

    /// The state of a graph the engine asked for: starting until it runs and macOS has allowed capture.
    static func graph(_ target: EQTarget, isRunning: Bool, permission: CapturePermission) -> EngineState {
        isRunning && permission != .undetermined ? .running(target) : .starting(target)
    }
}

/// The tap and device the engine should run.
struct GraphSpec: Equatable {
    let target: EQTarget
    let output: EQOutput
    /// The target's process objects, sorted.
    let processes: [AudioObjectID]
}

/// Everything that decides whether the engine runs, read at one moment.
struct EngineInputs {
    var enabled: Bool
    var permission: CapturePermission
    /// The user turned the equalizer on or asked for access in settings this session, so a prompt is welcome.
    var userAsked: Bool
    var asleep: Bool
    var playing: PlayingApp?
    var output: EQOutput?
    /// The playing app's process objects.
    var processes: [AudioObjectID]
    var now: Date

    /// When the goal changes with no other input changing: when a paused app's grace period ends.
    var nextChange: Date? {
        guard let pausedSince = playing?.pausedSince else { return nil }
        let end = pausedSince + EngineGoal.pauseGrace
        return end > now ? end : nil
    }
}

/// What the engine should do now: stay idle in a state, or run a graph.
enum EngineGoal: Equatable {
    case idle(EngineState)
    case run(GraphSpec)

    /// How long the graph keeps running after the app pauses, so a quick resume continues without a gap.
    static let pauseGrace: TimeInterval = 5

    init(_ inputs: EngineInputs) {
        guard inputs.enabled else {
            self = .idle(.off)
            return
        }
        switch inputs.permission {
        case .denied:
            self = .idle(.needsPermission(.denied))
            return
        case .undetermined where !inputs.userAsked, .unknown where !inputs.userAsked:
            // Creating a tap shows the prompt, and only the user's own request may show it.
            self = .idle(.needsPermission(inputs.permission))
            return
        case .authorized, .undetermined, .unknown:
            break
        }
        guard !inputs.asleep else {
            self = .idle(.parked(.asleep))
            return
        }
        guard let playing = inputs.playing, playing.isAudible(at: inputs.now) else {
            self = .idle(.parked(.nothingPlaying))
            return
        }
        guard let output = inputs.output else {
            self = .idle(.parked(.noOutput))
            return
        }
        guard !output.isAggregate else {
            self = .idle(.parked(.aggregateOutput(device: output.name)))
            return
        }
        guard !inputs.processes.isEmpty else {
            self = .idle(.parked(.silentApp(name: playing.target.name)))
            return
        }
        self = .run(GraphSpec(target: playing.target, output: output, processes: inputs.processes))
    }
}
