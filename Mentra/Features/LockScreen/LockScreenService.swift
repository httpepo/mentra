import AppKit
import Observation

/// Shows the Now Playing card on the lock screen and, when the user asks, keeps the display on for it.
/// Both follow from one read of the lock, the playback and the preferences, taken again on every change.
@MainActor
final class LockScreenService {
    private let lock: LockStateMonitor
    private let nowPlaying: NowPlayingService
    private let displayHold = KeepAwake()
    private var stage = Stage.hidden
    private var music = MusicActivity.idle
    private var holdEnd: Date?
    private var holdTimer: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    #if DEBUG
    private var preview: LockScreenPanel?
    #endif

    init(lock: LockStateMonitor, nowPlaying: NowPlayingService) {
        self.lock = lock
        self.nowPlaying = nowPlaying
    }

    func start() {
        guard observers.isEmpty else { return }
        observers = [UserDefaults.didChangeNotification, NSApplication.didChangeScreenParametersNotification].map {
            NotificationCenter.default.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        observe()
    }

    #if DEBUG
    /// Debug builds only: shows the card as an ordinary floating panel at the spot it takes on `screen`'s lock
    /// screen, without ever going above the lock screen. Nil removes it. The card shows the song that is playing.
    func previewCard(on screen: NSScreen?) {
        preview?.orderOut(nil)
        preview = nil
        guard let screen else { return }
        let panel = LockScreenPanel(nowPlaying: nowPlaying)
        panel.level = .floating
        if HiddenCopy.isOn { HiddenCopy.hide(panel, layersBelowDesktop: 4) }
        panel.place(CardGeometry(screen: screen.frame, offset: LockScreenSettings.current.offset))
        panel.orderFrontRegardless()
        preview = panel
    }
    #endif

    /// Applies the current inputs, then runs again after the next change to the lock or the playback.
    private func observe() {
        let inputs = withObservationTracking { currentInputs } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
        apply(inputs)
    }

    /// Applies the current inputs when no observed value changed: preferences, screens, the hold running out.
    private func refresh() {
        apply(currentInputs)
    }

    private var currentInputs: Inputs {
        Inputs(locked: lock.isLocked, lockedSince: lock.lockedSince, displayAsleep: lock.isDisplayAsleep,
               playback: nowPlaying.playback, settings: .current)
    }

    /// Converges the panel and the display hold to `inputs`. Applying the same inputs again changes nothing.
    private func apply(_ inputs: Inputs) {
        let now = Date()
        music = music.updated(isPlaying: inputs.playback.isPlaying, at: now)
        let visibility = CardVisibility(locked: inputs.locked, displayAsleep: inputs.displayAsleep,
                                        enabled: inputs.settings.showsCard, playback: inputs.playback)
        switch (visibility, inputs.settings.display.screen) {
        case (.shown, let screen?):
            show(at: CardGeometry(screen: screen.frame, offset: inputs.settings.offset))
        case (.shown, nil):
            hide(fadingFor: 0)
        case (.hidden(let reason), _):
            hide(fadingFor: reason.fadeOut)
        }
        holdDisplay(until: inputs.settings.keepAwake?.holdUntil(at: now, lockedSince: inputs.lockedSince, music: music))
    }

    // MARK: Card

    /// Where the card's panel is. A panel exists only while it is on screen.
    private enum Stage {
        case hidden
        case shown(LockScreenPanel)
        /// The song went away: the card fades out, then the task orders the panel out.
        case leaving(LockScreenPanel, Task<Void, Never>)
    }

    private func show(at geometry: CardGeometry) {
        switch stage {
        case .shown(let panel):
            panel.place(geometry)
        case .leaving(let panel, let removal):
            removal.cancel()
            panel.place(geometry)
            reveal(panel)
        case .hidden:
            let panel = LockScreenPanel(nowPlaying: nowPlaying)
            panel.place(geometry)
            panel.alphaValue = 0
            reveal(panel)
        }
    }

    /// Orders the panel in above the lock screen and fades it in. It attaches on every show, because the window
    /// server can forget the arrangement across lock and wake cycles.
    private func reveal(_ panel: LockScreenPanel) {
        stage = .shown(panel)
        panel.orderFrontRegardless()
        LockScreenSpace.attach(panel, levelOffset: 3)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = CardVisibility.fadeIn
            panel.animator().alphaValue = 1
        }
    }

    /// Orders the panel out at once, or after `fade` seconds while the card fades itself out. A later instant
    /// hide, such as an unlock, cuts a fade short.
    private func hide(fadingFor fade: TimeInterval) {
        switch stage {
        case .hidden:
            break
        case .shown(let panel) where fade == 0:
            remove(panel)
        case .shown(let panel):
            stage = .leaving(panel, Task { [weak self] in
                try? await Task.sleep(for: .seconds(fade))
                guard !Task.isCancelled else { return }
                self?.remove(panel)
            })
        case .leaving(let panel, let removal) where fade == 0:
            removal.cancel()
            remove(panel)
        case .leaving:
            break
        }
    }

    private func remove(_ panel: LockScreenPanel) {
        panel.orderOut(nil)
        stage = .hidden
    }

    // MARK: Display hold

    /// Holds the display awake until `end`, or releases it now when `end` is nil, and comes back at `end`.
    private func holdDisplay(until end: Date?) {
        displayHold.set(end != nil)
        guard end != holdEnd else { return }
        holdEnd = end
        holdTimer?.cancel()
        guard let end else { return }
        holdTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(end.timeIntervalSinceNow, 0)))
            guard !Task.isCancelled, let self else { return }
            holdEnd = nil
            refresh()
        }
    }
}

/// Everything the card and the display hold follow, read in one place so observation tracks exactly this.
private struct Inputs {
    var locked: Bool
    var lockedSince: Date?
    var displayAsleep: Bool
    var playback: Playback
    var settings: LockScreenSettings
}

/// The preferences the service acts on. The card reads its lyrics switch itself.
private struct LockScreenSettings {
    var showsCard: Bool
    var display: LockScreenDisplay
    var offset: Double
    /// Nil lets the display sleep as usual.
    var keepAwake: KeepAwakeRule?

    static var current: LockScreenSettings {
        let showsCard = Prefs.get(Prefs.lockScreenShowCard)
        let minutes = Prefs.get(Prefs.lockScreenKeepAwakeMinutes)
        return LockScreenSettings(showsCard: showsCard,
                                  display: Prefs.get(Prefs.lockScreenDisplay),
                                  offset: Prefs.get(Prefs.lockScreenOffset),
                                  keepAwake: showsCard && Prefs.get(Prefs.lockScreenKeepAwake)
                                      ? KeepAwakeRule(limit: TimeInterval(minutes * 60)) : nil)
    }
}
