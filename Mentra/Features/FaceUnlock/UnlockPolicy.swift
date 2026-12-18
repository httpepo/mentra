import Foundation

/// What Face Unlock needs before it can work at all, in the order the settings list them.
enum FaceUnlockRequirement: CaseIterable, Hashable {
    case camera
    case accessibility
    case face
    case password
}

/// Everything the safeguards look at, captured at one instant.
struct UnlockConditions {
    var missing: Set<FaceUnlockRequirement>
    var isEnabled: Bool
    /// Whether the user has unlocked the Mac themselves since Mentra started.
    var userUnlockedSinceLaunch: Bool
    /// When the current lock began, or nil while the Mac is unlocked.
    var lockedSince: Date?
    var failedScans: Int
    var now: Date
}

/// Why Face Unlock may not unlock the Mac right now.
enum UnlockBlock: Equatable {
    case missing([FaceUnlockRequirement])
    case turnedOff
    case notLocked
    /// Like an iPhone after a restart: the first unlock after Mentra starts takes the password.
    case awaitingPasswordUnlock
    case windowExpired
    /// Too many failed scans during this lock. The password is the only way in until the next lock.
    case lockedOut
}

enum UnlockVerdict: Equatable {
    case allowed
    case blocked(UnlockBlock)
}

/// The safeguards, as one pure rule: may a scan unlock the Mac now?
struct UnlockPolicy: Equatable {
    /// How long after the lock began Face Unlock still works.
    var window: TimeInterval
    var maxFailedScans = 3

    func verdict(_ conditions: UnlockConditions) -> UnlockVerdict {
        if !conditions.missing.isEmpty {
            return .blocked(.missing(FaceUnlockRequirement.allCases.filter(conditions.missing.contains)))
        }
        if !conditions.isEnabled { return .blocked(.turnedOff) }
        guard let lockedSince = conditions.lockedSince else { return .blocked(.notLocked) }
        if !conditions.userUnlockedSinceLaunch { return .blocked(.awaitingPasswordUnlock) }
        if conditions.now.timeIntervalSince(lockedSince) >= window { return .blocked(.windowExpired) }
        if conditions.failedScans >= maxFailedScans { return .blocked(.lockedOut) }
        return .allowed
    }
}
