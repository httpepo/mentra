import AppKit

/// Puts windows above the macOS lock screen. There is no public API for this: the window server draws
/// Spaces in order of their absolute level, so Mentra creates one Space of its own at a level above the
/// lock screen's and moves its lock-screen windows into it.
///
/// Windows attached here must be borderless, non-activating panels that never become key, so the
/// password field always keeps keyboard focus.
@MainActor
enum LockScreenSpace {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
    private typealias SpaceSetAbsoluteLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    // These two return nothing: reading a result from them reads a leftover register.
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Void
    private typealias AddWindows = @convention(c) (Int32, UInt64, CFArray, Int32) -> Void
    private typealias CopySpacesForWindows = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?

    private static let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let mainConnection = function("SLSMainConnectionID", as: MainConnection.self)
    private static let spaceCreate = function("SLSSpaceCreate", as: SpaceCreate.self)
    private static let setAbsoluteLevel = function("SLSSpaceSetAbsoluteLevel", as: SpaceSetAbsoluteLevel.self)
    private static let showSpaces = function("SLSShowSpaces", as: ShowSpaces.self)
    private static let addWindows = function("SLSSpaceAddWindowsAndRemoveFromSpaces", as: AddWindows.self)
    private static let copySpacesForWindows = function("SLSCopySpacesForWindows", as: CopySpacesForWindows.self)

    /// The Space's absolute level. The lock screen's own Space sits below it.
    private static let absoluteLevel: Int32 = 400
    /// Flags for `SLSSpaceAddWindowsAndRemoveFromSpaces`: also take the windows out of every other Space.
    private static let removeFromOtherSpaces: Int32 = 7
    /// A `SLSCopySpacesForWindows` mask wide enough to include Spaces Mentra creates. The masks for
    /// ordinary desktop and full-screen Spaces leave them out.
    private static let anySpaceMask: Int32 = 0xFFFF

    private static var space: UInt64?

    private static func function<T>(_ name: String, as type: T.Type) -> T? {
        skyLight.flatMap { dlsym($0, name) }.map { unsafeBitCast($0, to: type) }
    }

    /// Moves `window` above the lock screen, `levelOffset` levels over the shield the lock screen draws, so
    /// several Mentra windows can stack in a known order. Call it after the window is ordered in, and again
    /// on every lock: the window server forgets the arrangement across some lock and wake cycles.
    /// Returns whether the window server reports the window in Mentra's Space afterwards.
    @discardableResult
    static func attach(_ window: NSWindow, levelOffset: Int = 1) -> Bool {
        window.canBecomeVisibleWithoutLogin = true
        window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + levelOffset)
        guard window.windowNumber > 0, let connection = mainConnection?(), let addWindows, let showSpaces,
              let copySpacesForWindows, let space = ensureSpace(connection: connection) else { return false }
        let windows = [NSNumber(value: window.windowNumber)] as CFArray
        showSpaces(connection, [NSNumber(value: space)] as CFArray)
        addWindows(connection, space, windows, removeFromOtherSpaces)
        let spaces = copySpacesForWindows(connection, anySpaceMask, windows)?.takeRetainedValue() as? [NSNumber] ?? []
        return spaces.contains { $0.uint64Value == space }
    }

    private static func ensureSpace(connection: Int32) -> UInt64? {
        if let space { return space }
        guard let spaceCreate, let setAbsoluteLevel else { return nil }
        let created = spaceCreate(connection, 1, nil)
        guard created != 0 else { return nil }
        _ = setAbsoluteLevel(connection, created, absoluteLevel)
        space = created
        return created
    }
}
