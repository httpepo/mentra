import CoreGraphics

enum StepDirection: Equatable {
    case up, down
}

enum VolumeAction: Equatable {
    case up, down, mute
}

enum MediaKey: Equatable {
    case volume(VolumeAction)
    case brightness(StepDirection)

    static let byCode: [Int: MediaKey] = [
        0: .volume(.up), 1: .volume(.down), 7: .volume(.mute),
        2: .brightness(.up), 3: .brightness(.down),
    ]
}

struct MediaKeyEvent: Equatable {
    var key: MediaKey
    var isDown: Bool
    var isRepeat: Bool
    var fineStep: Bool

    var acts: Bool { isDown && !(isRepeat && key == .volume(.mute)) }
}

extension MediaKeyEvent {
    init?(subtype: Int, data1: Int, flags: CGEventFlags) {
        let state = data1 & 0xFF00
        guard subtype == 8, state == 0x0A00 || state == 0x0B00,
              let key = MediaKey.byCode[(data1 & 0xFFFF_0000) >> 16] else { return nil }
        let option = flags.contains(.maskAlternate)
        let shift = flags.contains(.maskShift)
        guard shift || !option else { return nil }
        self.init(key: key, isDown: state == 0x0A00, isRepeat: data1 & 1 == 1, fineStep: option && shift)
    }
}

func nextLevel(_ level: Float, _ direction: StepDirection, fine: Bool) -> Float {
    let steps: Float = fine ? 64 : 16
    let nearest = (level * steps).rounded()
    let target = direction == .up ? nearest + 1 : nearest - 1
    return min(max(target / steps, 0), 1)
}

struct VolumeState: Equatable {
    var level: Float
    var isMuted: Bool

    func after(_ action: VolumeAction, fine: Bool) -> VolumeState {
        switch action {
        case .mute: VolumeState(level: level, isMuted: !isMuted)
        case .up: VolumeState(level: nextLevel(level, .up, fine: fine), isMuted: false)
        case .down: VolumeState(level: nextLevel(level, .down, fine: fine), isMuted: isMuted)
        }
    }
}
