import IOKit.pwr_mgt

/// Holds a power assertion that stops the display from sleeping while "Keep Display Awake" is on.
@MainActor
final class KeepAwake {
    private var assertion: IOPMAssertionID = 0

    var isActive: Bool { assertion != 0 }

    func set(_ on: Bool) {
        if on, assertion == 0 {
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                        "Mentra: Keep Display Awake" as CFString,
                                        &assertion)
        } else if !on, assertion != 0 {
            IOPMAssertionRelease(assertion)
            assertion = 0
        }
    }
}
