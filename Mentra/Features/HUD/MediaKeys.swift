import CoreGraphics

/// Which way a key moves a level.
enum StepDirection: Equatable {
    case up, down
}

/// What a volume key asks for.
enum VolumeAction: Equatable {
    case up, down, mute
}

/// A hardware media key that Mentra can act on.
enum MediaKey: Equatable {
    case volume(VolumeAction)
    case brightness(StepDirection)

    /// The key codes (NX_KEYTYPE_*) macOS puts in a media key event.
    static let byCode: [Int: MediaKey] = [
        0: .volume(.up), 1: .volume(.down), 7: .volume(.mute),
        2: .brightness(.up), 3: .brightness(.down),
    ]
}

/// One press, repeat or release of a media key.
struct MediaKeyEvent: Equatable {
    var key: MediaKey
    var isDown: Bool
    var isRepeat: Bool
    /// Option+Shift was held, so the level moves a quarter step, as it does in macOS.
    var fineStep: Bool

    /// Whether the event changes something: a press, or a repeat of a held key. A held mute key acts
    /// once, so it does not flip the mute on and off.
    var acts: Bool { isDown && !(isRepeat && key == .volume(.mute)) }
}

extension MediaKeyEvent {
    /// Decodes a system-defined event, or returns nil when it is not a media key Mentra handles.
    /// Media keys have subtype 8. `data1` holds the key code in bits 16-31, the key state in bits 8-15
    /// (0x0A down, 0x0B up) and the repeat flag in bit 0. With Option alone the key is left to macOS,
    /// which opens the matching settings pane.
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

/// Moves a 0...1 level one step, the way macOS moves volume and brightness: 16 steps, or 64 when `fine`.
/// The level first snaps to the nearest step boundary. So a press always moves it visibly, at least half
/// a step, and a level that a device stored slightly off a boundary steps on from that boundary.
/// The result stays within 0...1.
func nextLevel(_ level: Float, _ direction: StepDirection, fine: Bool) -> Float {
    let steps: Float = fine ? 64 : 16
    let nearest = (level * steps).rounded()
    let target = direction == .up ? nearest + 1 : nearest - 1
    return min(max(target / steps, 0), 1)
}

/// What the output device plays at.
struct VolumeState: Equatable {
    var level: Float
    var isMuted: Bool

    /// The state after a volume key press. Mute toggles. Raising the volume also unmutes.
    /// Lowering it leaves the mute as it was.
    func after(_ action: VolumeAction, fine: Bool) -> VolumeState {
        switch action {
        case .mute: VolumeState(level: level, isMuted: !isMuted)
        case .up: VolumeState(level: nextLevel(level, .up, fine: fine), isMuted: false)
        case .down: VolumeState(level: nextLevel(level, .down, fine: fine), isMuted: isMuted)
        }
    }
}
