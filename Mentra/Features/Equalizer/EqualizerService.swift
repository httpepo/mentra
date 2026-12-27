import AppKit
import CoreAudio
import Observation

extension Prefs {
    static let equalizerEnabled = PrefKey("eq.enabled", false)
    static let equalizerProfiles = PrefKey("eq.profiles", "")
    static let equalizerRecentApps = PrefKey("eq.recentApps", "")
}

struct EQAppInfo {
    let name: String
    let icon: NSImage?
}

@MainActor
@Observable
final class EqualizerService {
    private(set) var state: EngineState = .off
    private(set) var permission: CapturePermission = .unknown
    private(set) var isEnabled = false
    private(set) var profiles = EQProfiles()
    private(set) var recentApps: [String] = []

    private let nowPlaying: NowPlayingService
    private let graph = EQAudioGraph()
    @ObservationIgnored private var lastPlayed: PlayingApp?
    @ObservationIgnored private var request: GraphRequest?
    @ObservationIgnored private var graphIsRunning = false
    @ObservationIgnored private var postedCoefficients: [Double] = []
    @ObservationIgnored private var failedSpec: GraphSpec?
    @ObservationIgnored private var userAsked = false
    @ObservationIgnored private var asleep = false
    @ObservationIgnored private var started = false
    @ObservationIgnored private var hardwareListeners: [HALListener] = []
    @ObservationIgnored private var outputListener: HALListener?
    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    @ObservationIgnored private var wakeUp: Task<Void, Never>?
    @ObservationIgnored private var permissionPoll: Task<Void, Never>?
    @ObservationIgnored private var appInfo: [String: EQAppInfo] = [:]
    @ObservationIgnored private var nextRequestID = 0

    init(nowPlaying: NowPlayingService) {
        self.nowPlaying = nowPlaying
    }

    func start() {
        guard !started else { return }
        started = true
        isEnabled = Prefs.get(Prefs.equalizerEnabled)
        profiles = EQProfiles(json: Prefs.get(Prefs.equalizerProfiles))
        recentApps = Self.recentApps(from: Prefs.get(Prefs.equalizerRecentApps))
        permission = CapturePermission.current()
        followNowPlaying()
        listenToHardware()
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.willSleepNotification) { service in
            service.asleep = true
            service.reconcile()
        }
        observe(workspace, NSWorkspace.didWakeNotification) { service in
            service.asleep = false
            service.refreshPermission()
            service.reconcile()
        }
        observe(.default, UserDefaults.didChangeNotification) { $0.preferencesChanged() }
        observe(.default, NSApplication.didBecomeActiveNotification) { $0.refreshPermission() }
        reconcile()
    }

    func setEnabled(_ enabled: Bool) {
        Prefs.set(Prefs.equalizerEnabled, enabled)
        isEnabled = enabled
        if enabled {
            askForAccess()
        } else {
            reconcile()
        }
    }

    func askForAccess() {
        userAsked = true
        if permission == .undetermined || permission == .unknown {
            graph.requestPermission()
        }
        reconcile()
    }

    func curve(for owner: CurveOwner) -> EQCurve {
        profiles.curve(for: owner)
    }

    func hasOwnCurve(_ owner: CurveOwner) -> Bool {
        profiles.hasOwnCurve(owner)
    }

    func setCurve(_ curve: EQCurve, for owner: CurveOwner) {
        var profiles = self.profiles
        profiles.set(curve, for: owner)
        save(profiles)
    }

    func reset(_ owner: CurveOwner) {
        var profiles = self.profiles
        profiles.reset(owner)
        save(profiles)
    }

    var pickerApps: [String] {
        recentApps + profiles.appCurves.keys.filter { !recentApps.contains($0) }.sorted()
    }

    var target: EQTarget? {
        switch state {
        case .starting(let target), .running(let target): target
        default: nil
        }
    }

    func info(forApp bundleID: String) -> EQAppInfo {
        if let cached = appInfo[bundleID] { return cached }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        let icon = (running?.icon ?? url.map { NSWorkspace.shared.icon(forFile: $0.path) })?.copy() as? NSImage
        icon?.size = NSSize(width: 16, height: 16)
        let info = EQAppInfo(name: running?.localizedName ?? url?.deletingPathExtension().lastPathComponent ?? bundleID,
                             icon: icon)
        appInfo[bundleID] = info
        return info
    }

    private func save(_ profiles: EQProfiles) {
        guard profiles != self.profiles else { return }
        self.profiles = profiles
        Prefs.set(Prefs.equalizerProfiles, profiles.json)
        postCurve()
    }

    private func reconcile() {
        let inputs = readInputs()
        switch EngineGoal(inputs) {
        case .idle(let idle):
            failedSpec = nil
            if request != nil {
                request = nil
                graph.converge(to: nil)
            }
            show(idle)
        case .run(let spec) where spec == failedSpec:
            break
        case .run(let spec) where spec == request?.spec:
            show(.graph(spec.target, isRunning: graphIsRunning, permission: permission))
        case .run(let spec):
            run(spec)
        }
        scheduleWakeUp(at: inputs.nextChange)
        updatePermissionPoll()
    }

    private func readInputs() -> EngineInputs {
        let now = Date()
        var inputs = EngineInputs(enabled: isEnabled, permission: permission, userAsked: userAsked, asleep: asleep,
                                  playing: lastPlayed, output: nil, processes: [], now: now)
        if isEnabled, let playing = lastPlayed, playing.isAudible(at: now) {
            inputs.output = EQOutput.current()
            inputs.processes = AppAudio.processes(ofApp: playing.target.bundleID)
        }
        return inputs
    }

    private func run(_ spec: GraphSpec) {
        failedSpec = nil
        nextRequestID += 1
        let coefficients = coefficients(for: spec)
        let request = GraphRequest(id: nextRequestID, spec: spec,
                                   renderer: EQRenderer(sampleRate: spec.output.sampleRate, coefficients: coefficients))
        self.request = request
        postedCoefficients = coefficients
        graphIsRunning = false
        show(.starting(spec.target))
        graph.converge(to: request) { [weak self] id, outcome in self?.graphReported(id, outcome) }
    }

    private func graphReported(_ id: Int, _ outcome: EQAudioGraph.Outcome) {
        guard let request, request.id == id else { return }
        switch outcome {
        case .running:
            graphIsRunning = true
            show(.graph(request.spec.target, isRunning: true, permission: permission))
        case .failed(let message):
            NSLog("Mentra: equalizer could not start on \(request.spec.target.bundleID): \(message)")
            failedSpec = request.spec
            self.request = nil
            show(.failed(message))
        }
    }

    private func coefficients(for spec: GraphSpec) -> [Double] {
        EQChain(gains: profiles.curve(forApp: spec.target.bundleID).gains, sampleRate: spec.output.sampleRate).packed
    }

    private func postCurve() {
        guard let request else { return }
        let coefficients = coefficients(for: request.spec)
        guard coefficients != postedCoefficients else { return }
        postedCoefficients = coefficients
        request.renderer.post(coefficients)
    }

    private func show(_ state: EngineState) {
        if state != self.state { self.state = state }
    }

    private func followNowPlaying() {
        let playback = withObservationTracking {
            nowPlaying.playback
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.followNowPlaying()
                self?.reconcile()
            }
        }
        notePlayback(playback)
    }

    private func notePlayback(_ playback: Playback) {
        if case .playing(let track, _) = playback, let bundleID = track.bundleID {
            lastPlayed = PlayingApp(target: EQTarget(bundleID: bundleID, name: info(forApp: bundleID).name), pausedSince: nil)
            remember(bundleID)
        } else if let last = lastPlayed, last.pausedSince == nil {
            lastPlayed = PlayingApp(target: last.target, pausedSince: Date())
        }
    }

    private func remember(_ bundleID: String) {
        guard recentApps.first != bundleID else { return }
        recentApps = [bundleID] + recentApps.filter { $0 != bundleID }.prefix(11)
        Prefs.set(Prefs.equalizerRecentApps, recentApps.joined(separator: "\n"))
    }

    private static func recentApps(from stored: String) -> [String] {
        stored.split(separator: "\n").map(String.init)
    }

    private func preferencesChanged() {
        let recent = Self.recentApps(from: Prefs.get(Prefs.equalizerRecentApps))
        if recent != recentApps { recentApps = recent }
        let enabled = Prefs.get(Prefs.equalizerEnabled)
        let profiles = EQProfiles(json: Prefs.get(Prefs.equalizerProfiles))
        guard enabled != isEnabled || profiles != self.profiles else { return }
        isEnabled = enabled
        if profiles != self.profiles {
            self.profiles = profiles
            postCurve()
        }
        reconcile()
    }

    private func listenToHardware() {
        hardwareListeners = [
            HALListener(HAL.system, kAudioHardwarePropertyDefaultOutputDevice) { [weak self] in
                self?.followOutputSampleRate()
                self?.reconcile()
            },
            HALListener(HAL.system, kAudioHardwarePropertyProcessObjectList) { [weak self] in self?.reconcile() },
            HALListener(HAL.system, kAudioHardwarePropertyServiceRestarted) { [weak self] in
                Task { @MainActor in self?.audioServiceRestarted() }
            },
        ]
        followOutputSampleRate()
    }

    private func followOutputSampleRate() {
        outputListener = HAL.uint32(HAL.system, kAudioHardwarePropertyDefaultOutputDevice).map {
            HALListener($0, kAudioDevicePropertyNominalSampleRate) { [weak self] in self?.reconcile() }
        }
    }

    private func audioServiceRestarted() {
        graph.forget()
        request = nil
        listenToHardware()
        reconcile()
    }

    private func refreshPermission() {
        let current = CapturePermission.current()
        guard current != permission else { return }
        permission = current
        reconcile()
    }

    private func updatePermissionPoll() {
        guard isEnabled, userAsked, permission == .undetermined else {
            permissionPoll?.cancel()
            permissionPoll = nil
            return
        }
        guard permissionPoll == nil else { return }
        permissionPoll = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.refreshPermission()
            }
        }
    }

    private func scheduleWakeUp(at date: Date?) {
        wakeUp?.cancel()
        wakeUp = date.map { date in
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(date.timeIntervalSinceNow, 0) + 0.05))
                guard !Task.isCancelled else { return }
                self?.reconcile()
            }
        }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name,
                         _ handler: @escaping (EqualizerService) -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { handler(self) } }
        }
        observers.append((center, token))
    }
}
