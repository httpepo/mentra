import AppKit
import Carbon.HIToolbox

@MainActor
enum PasteKey {
    static var isAllowed: Bool { AXIsProcessTrusted() }

    static func press() {
        let layout = TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue()
        let paste = keyCode(typing: "v", in: layout) ?? CGKeyCode(kVK_ANSI_V), command = CGKeyCode(kVK_Command)
        let source = CGEventSource(stateID: .hidSystemState)
        let presses: [(key: CGKeyCode, isDown: Bool, flags: CGEventFlags)] = [
            (command, true, .maskCommand), (paste, true, .maskCommand), (paste, false, .maskCommand), (command, false, []),
        ]
        for press in presses {
            let event = CGEvent(keyboardEventSource: source, virtualKey: press.key, keyDown: press.isDown)
            event?.flags = press.flags
            event?.post(tap: .cghidEventTap)
        }
    }

    static func keyCode(typing character: String, in layout: TISInputSource) -> CGKeyCode? {
        guard let property = TISGetInputSourceProperty(layout, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        return data.withUnsafeBytes { bytes in
            guard let keys = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
            return (0..<128).first { code in
                var deadKeys: UInt32 = 0, count = 0, units = [UniChar](repeating: 0, count: 4)
                UCKeyTranslate(keys, code, UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8), UInt32(LMGetKbdType()),
                               OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, units.count, &count, &units)
                return String(utf16CodeUnits: units, count: count) == character
            }
        }
    }
}
