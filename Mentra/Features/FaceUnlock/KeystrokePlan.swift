import CoreGraphics

enum KeyCode: CGKeyCode {
    case a = 0x00
    case returnKey = 0x24
    case command = 0x37
    case shift = 0x38
}

enum KeyStep: Equatable {
    case wake
    case pause(milliseconds: Int)
    case key(KeyCode, isDown: Bool, flags: CGEventFlags)
    case text([UInt16], isDown: Bool)
}

enum KeystrokePlan {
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
