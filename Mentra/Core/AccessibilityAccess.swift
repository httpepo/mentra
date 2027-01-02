import AppKit

enum AccessibilityAccess {
    static var isGranted: Bool {
        guard #available(macOS 27.3, *) else { return AXIsProcessTrusted() }
        return AXIsProcessTrustedWithOptions(
            [kAXTrustedCheckOptionTargetBundleIdentifier: kAXTrustedCheckTargetAllApplications] as CFDictionary)
    }

    static var name: String { hasDialog ? "Accessibility" : "System & App Protection Override" }

    static var steps: String? {
        hasDialog ? nil : "In System Settings, click +, choose Mentra, then click Override System Protections. "
            + "The Choose Apps option is not enough."
    }

    static func request() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
        if !hasDialog { openSettings() }
    }

    static func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    private static var hasDialog: Bool {
        if #available(macOS 27.3, *) { false } else { true }
    }
}
