import AppKit
import Observation

/// Whether the user's session is locked and whether the displays are asleep. One source of truth for
/// every feature that behaves differently on the lock screen.
@MainActor
@Observable
final class LockStateMonitor {
    private(set) var isLocked = false
    /// When the current lock began, or nil while unlocked.
    private(set) var lockedSince: Date?
    private(set) var isDisplayAsleep = false

    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    func start() {
        guard observers.isEmpty else { return }
        let distributed = DistributedNotificationCenter.default()
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked",
                     "com.apple.screenLockUIIsShown", "com.apple.screenLockUIIsHidden"] {
            observe(distributed, Notification.Name(name)) { $0.refresh() }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.screensDidSleepNotification) { $0.isDisplayAsleep = true }
        observe(workspace, NSWorkspace.screensDidWakeNotification) { monitor in
            monitor.isDisplayAsleep = false
            monitor.refresh()
        }
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification) { $0.refresh() }
        refresh()
        // A missed unlock notification would leave lock-screen windows up, so check every second while locked.
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                if self.isLocked { self.apply(Self.sessionIsLocked()) }
            }
        }
    }

    /// The window server's own flag is the truth; the notifications only say when to look.
    /// It can lag the lock notification slightly, so look once more shortly after.
    private func refresh() {
        apply(Self.sessionIsLocked())
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.apply(Self.sessionIsLocked())
        }
    }

    private func apply(_ locked: Bool) {
        guard locked != isLocked else { return }
        isLocked = locked
        lockedSince = locked ? Date() : nil
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name,
                         _ handler: @escaping (LockStateMonitor) -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { handler(self) } }
        }
        observers.append((center, token))
    }

    static func sessionIsLocked() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return session["CGSSessionScreenIsLocked"] as? Bool ?? false
    }
}
