import CoreGraphics
import IOKit.pwr_mgt

/// Posts a `KeystrokePlan` at the HID level. That path reaches the lock screen's password field, which turns
/// on secure input, and it needs Accessibility access.
@MainActor
enum KeystrokeTyper {
    /// Posts `steps` in order. Before every step that is not a pause it asks `isLocked`, and stops at once
    /// when the answer is no or the task is cancelled. Returns whether every step went out.
    static func post(_ steps: [KeyStep], whileLocked isLocked: () -> Bool) async -> Bool {
        let source = CGEventSource(stateID: .hidSystemState)
        var activity: IOPMAssertionID = 0
        defer { if activity != 0 { IOPMAssertionRelease(activity) } }
        for step in steps {
            if case .pause(let milliseconds) = step {
                try? await Task.sleep(for: .milliseconds(milliseconds))
                continue
            }
            guard !Task.isCancelled, isLocked() else { return false }
            switch step {
            case .wake:
                IOPMAssertionDeclareUserActivity("Mentra Face Unlock" as CFString, kIOPMUserActiveLocal, &activity)
            case .key(let code, let isDown, let flags):
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: code.rawValue, keyDown: isDown) else {
                    return false
                }
                event.flags = flags
                event.post(tap: .cghidEventTap)
            case .text(let units, let isDown):
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: KeyCode.a.rawValue, keyDown: isDown) else {
                    return false
                }
                event.flags = []
                event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                event.post(tap: .cghidEventTap)
            case .pause:
                break
            }
        }
        return true
    }
}
