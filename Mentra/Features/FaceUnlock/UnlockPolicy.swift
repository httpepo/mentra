import Foundation

enum FaceUnlockRequirement: CaseIterable, Hashable {
    case camera
    case accessibility
    case face
    case password
}

struct UnlockConditions {
    var missing: Set<FaceUnlockRequirement>
    var isEnabled: Bool
    var userUnlockedSinceLaunch: Bool
    var lockedSince: Date?
    var failedScans: Int
    var now: Date
}

enum UnlockBlock: Equatable {
    case missing([FaceUnlockRequirement])
    case turnedOff
    case notLocked
    case awaitingPasswordUnlock
    case windowExpired
    case lockedOut
}

enum UnlockVerdict: Equatable {
    case allowed
    case blocked(UnlockBlock)
}

struct UnlockPolicy: Equatable {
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
