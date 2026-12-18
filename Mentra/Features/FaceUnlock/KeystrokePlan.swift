import CoreGraphics

/// The virtual key codes the unlock types (`kVK_` in Carbon's Events.h).
enum KeyCode: CGKeyCode {
    case a = 0x00
    case returnKey = 0x24
    case command = 0x37
    case shift = 0x38
}

/// One step of typing the saved password into the lock screen.
enum KeyStep: Equatable {
    /// Declares user activity, which wakes the display.
    case wake
    case pause(milliseconds: Int)
    case key(KeyCode, isDown: Bool, flags: CGEventFlags)
    /// Text the event carries itself, so the keyboard layout does not matter.
    case text([UInt16], isDown: Bool)
}

enum KeystrokePlan {
    /// Wakes the display, taps Shift to show and focus the password field, presses Command-A a quarter
    /// second later to clear it, types the password, then presses Return.
    static func unlock(typing password: String) -> [KeyStep] {
        var steps: [KeyStep] = [
            .wake,
            .key(.shift, isDown: true, flags: .maskShift),
            .key(.shift, isDown: false, flags: []),
            .pause(milliseconds: 250),
            .key(.command, isDown: true, flags: .maskCommand),
            .key(.a, isDown: true, flags: .maskCommand),
            .key(.a, isDown: false, flags: .maskCommand),
            .key(.command, isDown: false, flags: []),
            .pause(milliseconds: 20),
        ]
        for units in textUnits(password) {
            steps += [.text(units, isDown: true), .pause(milliseconds: 4),
                      .text(units, isDown: false), .pause(milliseconds: 8)]
        }
        steps += [.key(.returnKey, isDown: true, flags: []), .key(.returnKey, isDown: false, flags: [])]
        return steps
    }

    /// The text's UTF-16 units, one per event, except that a surrogate pair goes as one event:
    /// half of a pair is not a character.
    static func textUnits(_ text: String) -> [[UInt16]] {
        var events: [[UInt16]] = []
        for unit in text.utf16 {
            if UTF16.isTrailSurrogate(unit), let last = events.last, last.count == 1, UTF16.isLeadSurrogate(last[0]) {
                events[events.count - 1].append(unit)
            } else {
                events.append([unit])
            }
        }
        return events
    }
}
