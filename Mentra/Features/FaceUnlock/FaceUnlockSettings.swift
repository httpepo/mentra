import Foundation

extension Prefs {
    static let faceUnlockEnabled = PrefKey("faceUnlock.enabled", false)
    static let faceUnlockMatchThreshold = PrefKey("faceUnlock.matchThreshold", 0.55)
    static let faceUnlockRequireBlink = PrefKey("faceUnlock.requireBlink", true)
    static let faceUnlockRequireHeadTurn = PrefKey("faceUnlock.requireHeadTurn", false)
    static let faceUnlockWindowMinutes = PrefKey("faceUnlock.unlockWindowMinutes", 60)
    static let faceUnlockScanSeconds = PrefKey("faceUnlock.scanSeconds", 5)
    static let faceUnlockScanOnWake = PrefKey("faceUnlock.scanOnWake", false)
}

/// Face Unlock's preferences, clamped to what the settings offer, so a value written with `defaults`
/// cannot loosen a safeguard.
struct FaceUnlockSettings {
    static let thresholdRange = 0.40...0.75
    static let windowChoices = [15, 60, 240]
    static let scanSecondsRange = 3...10

    var isEnabled: Bool
    var threshold: Float
    var liveness: LivenessCheck
    var windowMinutes: Int
    var scanSeconds: Int
    var scanOnWake: Bool

    static var current: FaceUnlockSettings {
        let windowMinutes = Prefs.get(Prefs.faceUnlockWindowMinutes)
        return FaceUnlockSettings(
            isEnabled: Prefs.get(Prefs.faceUnlockEnabled),
            threshold: Float(clamp(Prefs.get(Prefs.faceUnlockMatchThreshold), to: thresholdRange)),
            liveness: LivenessCheck(requireBlink: Prefs.get(Prefs.faceUnlockRequireBlink),
                                    alsoRequireHeadTurn: Prefs.get(Prefs.faceUnlockRequireHeadTurn)),
            windowMinutes: windowChoices.contains(windowMinutes) ? windowMinutes : Prefs.faceUnlockWindowMinutes.defaultValue,
            scanSeconds: clamp(Prefs.get(Prefs.faceUnlockScanSeconds), to: scanSecondsRange),
            scanOnWake: Prefs.get(Prefs.faceUnlockScanOnWake))
    }

    var policy: UnlockPolicy { UnlockPolicy(window: TimeInterval(windowMinutes * 60)) }
}

private func clamp<T: Comparable>(_ value: T, to range: ClosedRange<T>) -> T {
    min(max(value, range.lowerBound), range.upperBound)
}
