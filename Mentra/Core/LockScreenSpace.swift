import AppKit

@MainActor
enum LockScreenSpace {
    @discardableResult
    static func attach(_ window: NSWindow, levelOffset: Int = 1) -> Bool {
        window.canBecomeVisibleWithoutLogin = true
        window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + levelOffset)
        return PrivateSpace.lockScreen.attach(window)
    }
}
