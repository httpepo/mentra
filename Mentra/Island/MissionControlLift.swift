import AppKit

@MainActor
final class MissionControlLift {
    private static let postedBeforeMissionControlMoves = Notification.Name("NSApplicationDidChangeSafeVisibleFrameNotification")
    private var observer: NSObjectProtocol?
    private var descent: Task<Void, Never>?

    init() {
        observer = NotificationCenter.default.addObserver(forName: Self.postedBeforeMissionControlMoves,
                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.liftIsland() }
        }
    }

    private func liftIsland() {
        #if DEBUG
        if HiddenCopy.isOn { return }
        #endif
        guard !isShowingMenu else { return }
        PrivateSpace.island.lift(by: 1)
        descent?.cancel()
        descent = Task {
            repeat {
                try? await Task.sleep(for: .milliseconds(250))
                if Task.isCancelled { return }
            } while PrivateSpace.isAnyDesktopLifted
            PrivateSpace.island.lift(by: 0)
        }
    }

    private var isShowingMenu: Bool {
        NSApp.windows.contains { $0.isVisible && $0.level == .popUpMenu }
    }
}
