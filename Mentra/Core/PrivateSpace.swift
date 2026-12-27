import AppKit

@MainActor
enum PrivateSpace {
    case island, lockScreen

    private var absoluteLevel: Int32 {
        switch self {
        case .island: 0
        case .lockScreen: 400
        }
    }

    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
    private typealias SpaceSetAbsoluteLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    // These two return nothing: reading a result from them reads a leftover register.
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Void
    private typealias AddWindows = @convention(c) (Int32, UInt64, CFArray, Int32) -> Void
    private typealias CopySpacesForWindows = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias CopyDisplays = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias SpaceGetAbsoluteLevel = @convention(c) (Int32, UInt64) -> Int32

    private static let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let mainConnection = function("SLSMainConnectionID", as: MainConnection.self)
    private static let spaceCreate = function("SLSSpaceCreate", as: SpaceCreate.self)
    private static let setAbsoluteLevel = function("SLSSpaceSetAbsoluteLevel", as: SpaceSetAbsoluteLevel.self)
    private static let showSpaces = function("SLSShowSpaces", as: ShowSpaces.self)
    private static let addWindows = function("SLSSpaceAddWindowsAndRemoveFromSpaces", as: AddWindows.self)
    private static let copySpacesForWindows = function("SLSCopySpacesForWindows", as: CopySpacesForWindows.self)
    private static let copyDisplays = function("SLSCopyManagedDisplaySpaces", as: CopyDisplays.self)
    private static let getAbsoluteLevel = function("SLSSpaceGetAbsoluteLevel", as: SpaceGetAbsoluteLevel.self)

    private static let removeFromOtherSpaces: Int32 = 7
    private static let anySpaceMask: Int32 = 0xFFFF

    private static var created: [PrivateSpace: UInt64] = [:]

    private static func function<T>(_ name: String, as type: T.Type) -> T? {
        skyLight.flatMap { dlsym($0, name) }.map { unsafeBitCast($0, to: type) }
    }

    @discardableResult
    func attach(_ window: NSWindow) -> Bool {
        guard window.windowNumber > 0, let connection = Self.mainConnection?(), let addWindows = Self.addWindows,
              let showSpaces = Self.showSpaces, let copySpacesForWindows = Self.copySpacesForWindows,
              let space = ensureSpace(connection: connection) else { return false }
        let windows = [NSNumber(value: window.windowNumber)] as CFArray
        showSpaces(connection, [NSNumber(value: space)] as CFArray)
        addWindows(connection, space, windows, Self.removeFromOtherSpaces)
        let spaces = copySpacesForWindows(connection, Self.anySpaceMask, windows)?.takeRetainedValue() as? [NSNumber] ?? []
        return spaces.contains { $0.uint64Value == space }
    }

    func lift(by levels: Int32) {
        guard let connection = Self.mainConnection?(), let space = Self.created[self] else { return }
        _ = Self.setAbsoluteLevel?(connection, space, absoluteLevel + levels)
    }

    static var isAnyDesktopLifted: Bool {
        guard let connection = mainConnection?(), let getAbsoluteLevel,
              let displays = copyDisplays?(connection)?.takeRetainedValue() as? [[String: Any]] else { return false }
        return displays.flatMap { $0["Spaces"] as? [[String: Any]] ?? [] }
            .compactMap { $0["id64"] as? NSNumber }
            .contains { getAbsoluteLevel(connection, $0.uint64Value) > 0 }
    }

    private func ensureSpace(connection: Int32) -> UInt64? {
        if let space = Self.created[self] { return space }
        guard let spaceCreate = Self.spaceCreate, let setAbsoluteLevel = Self.setAbsoluteLevel else { return nil }
        let space = spaceCreate(connection, 1, nil)
        guard space != 0 else { return nil }
        _ = setAbsoluteLevel(connection, space, absoluteLevel)
        Self.created[self] = space
        return space
    }
}
