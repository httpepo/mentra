import CoreAudio
import Foundation

struct EQTarget: Hashable {
    let bundleID: String
    let name: String
}

struct PlayingApp: Equatable {
    let target: EQTarget
    let pausedSince: Date?

    func isAudible(at now: Date) -> Bool {
        pausedSince.map { now < $0 + EngineGoal.pauseGrace } ?? true
    }
}

struct EQOutput: Equatable {
    let id: AudioDeviceID
    let uid: String
    let name: String
    let transport: UInt32
    let isAggregate: Bool
    let sampleRate: Double
    let left: Int
    let right: Int
    let inputBufferCount: Int

    var needsDriftCompensation: Bool {
        [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE,
         kAudioDeviceTransportTypeAirPlay].contains(transport)
    }
}

enum ParkReason: Equatable {
    case nothingPlaying
    case asleep
    case noOutput
    case aggregateOutput(device: String)
    case silentApp(name: String)
}

enum EngineState: Equatable {
    case off
    case needsPermission
    case starting(EQTarget)
    case running(EQTarget)
    case parked(ParkReason)
    case failed(String)

    static func graph(_ target: EQTarget, isRunning: Bool, permission: PermissionStatus) -> EngineState {
        isRunning && permission != .notAsked ? .running(target) : .starting(target)
    }
}

struct GraphSpec: Equatable {
    let target: EQTarget
    let output: EQOutput
    let processes: [AudioObjectID]
}

struct EngineInputs {
    var enabled: Bool
    var permission: PermissionStatus
    var userAsked: Bool
    var asleep: Bool
    var playing: PlayingApp?
    var output: EQOutput?
    var processes: [AudioObjectID]
    var now: Date

    var nextChange: Date? {
        guard let pausedSince = playing?.pausedSince else { return nil }
        let end = pausedSince + EngineGoal.pauseGrace
        return end > now ? end : nil
    }
}

enum EngineGoal: Equatable {
    case idle(EngineState)
    case run(GraphSpec)

    static let pauseGrace: TimeInterval = 5

    init(_ inputs: EngineInputs) {
        guard inputs.enabled else {
            self = .idle(.off)
            return
        }
        guard inputs.permission == .allowed || inputs.permission == .notAsked && inputs.userAsked else {
            self = .idle(.needsPermission)
            return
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
