import AppKit

/// Shows volume and brightness changes in the notch.
/// With Accessibility access and "Replace System HUD" on, a media key tap takes over the volume and
/// brightness keys, so macOS shows no HUD of its own. In passive mode, without the tap, the service
/// still shows every change of the output volume, and the system HUD appears too.
@MainActor
final class HUDService {
    private let overlays: OverlayCenter
    private var tap: MediaKeyTap?
    private var volumeObserver: OutputVolumeObserver?
    private var accessibilityObserver: AccessibilityListObserver?
    private var notificationObservers: [NSObjectProtocol] = []
    /// Volume reports before this instant are echoes of Mentra's own writes, or a new output device settling in.
    private var quietUntil = ContinuousClock.now
    /// The brightness a running ramp ends at. Presses during the ramp step on from there.
    private var brightnessRamp: (target: Float, task: Task<Void, Never>)?
    private lazy var feedbackSound = NSSound(
        contentsOfFile: "/System/Library/LoginPlugins/BezelServices.loginPlugin/Contents/Resources/volume.aiff",
        byReference: true)

    init(overlays: OverlayCenter) {
        self.overlays = overlays
    }

    func start() {
        volumeObserver = OutputVolumeObserver { [weak self] change in self?.volumeChanged(change) }
        for name in [NSApplication.didBecomeActiveNotification, UserDefaults.didChangeNotification] {
            notificationObservers.append(NotificationCenter.default.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateTap() }
            })
        }
        accessibilityObserver = AccessibilityListObserver { [weak self] in self?.updateTap() }
        updateTap()
    }

    /// Runs the tap exactly while the user wants it and macOS allows it. Safe to call at any time.
    private func updateTap() {
        guard Prefs.get(Prefs.replaceSystemHUD), AXIsProcessTrusted() else {
            tap = nil
            return
        }
        guard tap == nil else { return }
        tap = MediaKeyTap { [weak self] event in
            guard event.key.isHandledByMentra else { return false }
            if event.acts {
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.handle(event) } }
            }
            return true
        }
    }

    private func handle(_ event: MediaKeyEvent) {
        switch event.key {
        case .volume(let action): changeVolume(action, fine: event.fineStep)
        case .brightness(let direction): changeBrightness(direction, fine: event.fineStep)
        }
    }

    // MARK: Volume

    /// Moves the volume one step and shows it, as a volume key does. The player's keyboard shortcuts use it.
    func stepVolume(_ direction: StepDirection) {
        changeVolume(direction == .up ? .up : .down, fine: false)
    }

    private func changeVolume(_ action: VolumeAction, fine: Bool) {
        guard let device = OutputVolume.defaultDevice(), let current = OutputVolume.state(of: device) else { return }
        let next = current.after(action, fine: fine)
        quietUntil = max(quietUntil, .now + .milliseconds(500))
        let applied = (next.isMuted == current.isMuted || OutputVolume.setMuted(next.isMuted, on: device))
            && (next.level == current.level || OutputVolume.setLevel(next.level, of: device))
        let shown = applied ? next : OutputVolume.state(of: device) ?? current
        overlays.post(.volume(VolumeEvent(shown)))
        if action != .mute, !shown.isMuted, Self.playsFeedback, let feedbackSound {
            feedbackSound.stop()
            feedbackSound.play()
        }
    }

    /// The user's "Play feedback when volume is changed" setting in Sound settings.
    private static var playsFeedback: Bool { UserDefaults.standard.bool(forKey: "com.apple.sound.beep.feedback") }

    private func volumeChanged(_ change: OutputVolumeObserver.Change) {
        switch change {
        case .device:
            // A new device reports its volume as it connects. That is not a change the user made,
            // and showing it would cover the System feature's AirPods overlay.
            quietUntil = max(quietUntil, .now + .seconds(1.5))
        case .volume:
            guard ContinuousClock.now >= quietUntil, let device = OutputVolume.defaultDevice(),
                  let state = OutputVolume.state(of: device) else { return }
            overlays.post(.volume(VolumeEvent(state)))
        }
    }

    // MARK: Brightness

    private func changeBrightness(_ direction: StepDirection, fine: Bool) {
        let display = DisplayBrightness.keyDisplay
        guard let current = DisplayBrightness.level(of: display) else { return }
        let target = nextLevel(brightnessRamp?.target ?? current, direction, fine: fine)
        brightnessRamp?.task.cancel()
        brightnessRamp = (target, Task { [weak self] in
            await Self.ramp(display, from: current, to: target)
            if !Task.isCancelled { self?.brightnessRamp = nil }
        })
        overlays.post(.brightness(BrightnessEvent(level: Double(target))))
    }

    /// Eases the brightness to `target` over about a tenth of a second instead of jumping there.
    private static func ramp(_ display: CGDirectDisplayID, from start: Float, to target: Float) async {
        let frames = 8
        for frame in 1...frames {
            let progress = Float(frame) / Float(frames)
            let eased = 1 - (1 - progress) * (1 - progress)
            DisplayBrightness.setLevel(start + (target - start) * eased, of: display)
            guard frame < frames else { return }
            try? await Task.sleep(for: .milliseconds(12))
            if Task.isCancelled { return }
        }
    }
}

extension MediaKey {
    /// Whether Mentra carries out this key right now. Otherwise the key goes to macOS, which shows its own HUD:
    /// when the output has no volume Mentra can set, the display has no brightness control, or the user
    /// switched this overlay off. Runs on the tap's thread.
    var isHandledByMentra: Bool {
        switch self {
        case .volume(let action):
            guard Prefs.get(Prefs.overlayEnabled(.volume)), let device = OutputVolume.defaultDevice() else { return false }
            return action == .mute ? OutputVolume.canMute(device) : OutputVolume.canSetLevel(of: device)
        case .brightness:
            return Prefs.get(Prefs.overlayEnabled(.brightness))
                && DisplayBrightness.level(of: DisplayBrightness.keyDisplay) != nil
        }
    }
}

/// Calls `action` on the main thread when macOS announces a change to the apps allowed to use
/// Accessibility, and again a second later in case `AXIsProcessTrusted` has not caught up yet.
/// It asks for immediate delivery: AppKit holds distributed notifications back while the app is
/// inactive, which a menu bar app nearly always is.
private final class AccessibilityListObserver: NSObject {
    private let action: @MainActor () -> Void

    init(action: @escaping @MainActor () -> Void) {
        self.action = action
        super.init()
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(listChanged), name: Notification.Name("com.apple.accessibility.api"),
            object: nil, suspensionBehavior: .deliverImmediately)
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
    }

    @objc private func listChanged() {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.action() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { self.action() } }
    }
}

extension Prefs {
    static let replaceSystemHUD = PrefKey("hud.replaceSystemHUD", true)
}

struct VolumeEvent: OverlayPayload {
    var level: Double
    var isMuted: Bool

    var symbolName: String {
        if isMuted || level == 0 { return "speaker.slash.fill" }
        if level < 1.0 / 3 { return "speaker.wave.1.fill" }
        return level < 2.0 / 3 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }
    var title: String { "Volume" }
    var meter: Double? { isMuted ? 0 : level }

    static let sample = VolumeEvent(level: 0.6, isMuted: false)
}

extension VolumeEvent {
    init(_ state: VolumeState) {
        self.init(level: Double(state.level), isMuted: state.isMuted)
    }
}

struct BrightnessEvent: OverlayPayload {
    var level: Double

    var symbolName: String { level < 0.5 ? "sun.min.fill" : "sun.max.fill" }
    var title: String { "Brightness" }
    var meter: Double? { level }

    static let sample = BrightnessEvent(level: 0.75)
}
