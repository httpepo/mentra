import AppKit
import SwiftUI

extension Prefs {
    static let lockSound = PrefKey("system.lockSound", false)
    static let unlockSound = PrefKey("system.unlockSound", false)
}

/// Plays a built-in sound when the screen locks or unlocks, for each one the user turned on.
@MainActor
final class LockSounds {
    private static let cues: [(notification: String, enabled: PrefKey<Bool>, sound: NSSound.Name)] = [
        ("com.apple.screenIsLocked", Prefs.lockSound, "Bottle"),
        ("com.apple.screenIsUnlocked", Prefs.unlockSound, "Tink"),
    ]

    private var observers: [NSObjectProtocol] = []

    func start() {
        guard observers.isEmpty else { return }
        let center = DistributedNotificationCenter.default()
        observers = Self.cues.map { cue in
            center.addObserver(forName: Notification.Name(cue.notification), object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    if Prefs.get(cue.enabled) { NSSound(named: cue.sound)?.play() }
                }
            }
        }
    }
}

/// The lock and unlock sound switches, for the Overlays settings pane.
struct SystemSettingsSection: View {
    @AppStorage(Prefs.lockSound) private var lockSound: Bool
    @AppStorage(Prefs.unlockSound) private var unlockSound: Bool

    var body: some View {
        Section("Lock Screen") {
            Toggle("Sound on Lock", isOn: $lockSound)
            Toggle("Sound on Unlock", isOn: $unlockSound)
        }
    }
}
