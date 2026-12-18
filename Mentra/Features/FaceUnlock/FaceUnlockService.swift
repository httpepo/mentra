import AppKit
import AVFoundation
import Observation
import os

/// What Face Unlock has in place right now.
struct FaceUnlockSetup: Equatable {
    var camera = AVAuthorizationStatus.notDetermined
    var accessibility = false
    var hasFace = false
    var hasPassword = false

    var missing: Set<FaceUnlockRequirement> {
        var missing = Set<FaceUnlockRequirement>()
        if camera != .authorized { missing.insert(.camera) }
        if !accessibility { missing.insert(.accessibility) }
        if !hasFace { missing.insert(.face) }
        if !hasPassword { missing.insert(.password) }
        return missing
    }
}

/// The settings pane's Test: a scan that shows its score and never types.
enum FaceTest: Equatable {
    case idle
    case scanning(bestScore: Float?)
    /// `passwordReadable` is nil when no password is saved.
    case finished(Result<Float, ScanFailure>, bestScore: Float?, passwordReadable: Bool?)
}

enum PasswordSaveOutcome: Equatable {
    case saved
    case incorrect
    case failed(String)
}

/// Face Unlock: a pill below the notch on the lock screen. A click scans the user's face, and on a match
/// Mentra types their saved login password. A normal camera has no depth sensor, so a photo or video can
/// fool it. `UnlockPolicy` decides when it may work at all.
@MainActor
@Observable
final class FaceUnlockService {
    private(set) var setup = FaceUnlockSetup()
    private(set) var phase = ScanPhase.idle
    /// Like an iPhone after a restart, Face Unlock waits for one unlock by the user after Mentra starts.
    private(set) var userUnlockedSinceLaunch = false
    private(set) var test = FaceTest.idle
    /// Something the settings pane should tell the user, such as why the saved password is gone.
    private(set) var notice: String?

    private let lock: LockStateMonitor
    @ObservationIgnored private let keychain = FaceUnlockKeychain()
    @ObservationIgnored private let log = Logger(subsystem: "app.mentra.Mentra", category: "faceUnlock")
    @ObservationIgnored private var template: FaceTemplate?
    @ObservationIgnored private var analyzer: FaceAnalyzer?
    @ObservationIgnored private var lockSession: LockSession?
    @ObservationIgnored private var displayWasAsleep = false
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var testTask: Task<Void, Never>?
    @ObservationIgnored private var pillTimer: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private lazy var pill = UnlockPillController { [weak self] in self?.startUnlockScan() }

    init(lock: LockStateMonitor) {
        self.lock = lock
    }

    func start() {
        guard observers.isEmpty else { return }
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshSetup() }
        })
        followLock()
        loadFace()
        lockChanged()
    }

    /// Re-reads the permissions and what the keychain holds. Reading whether an item exists never prompts.
    func refreshSetup() {
        setup = FaceUnlockSetup(camera: FaceCamera.authorization, accessibility: AXIsProcessTrusted(),
                                hasFace: template != nil, hasPassword: keychain.contains(.password))
    }

    // MARK: Lock screen

    private func followLock() {
        withObservationTracking {
            _ = lock.isLocked
            _ = lock.lockedSince
            _ = lock.isDisplayAsleep
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.followLock()
                self?.lockChanged()
            }
        }
    }

    private func lockChanged() {
        let screenWoke = displayWasAsleep && !lock.isDisplayAsleep
        displayWasAsleep = lock.isDisplayAsleep
        guard lock.isLocked, let since = lock.lockedSince else {
            // Face Unlock cannot work before this flag is set, so whoever unlocked, it was the user.
            if lockSession != nil { userUnlockedSinceLaunch = true }
            lockSession = nil
            endScan()
            testTask?.cancel()
            return
        }
        if lockSession?.since != since {
            lockSession = LockSession(since: since)
            endScan()
            testTask?.cancel()
            refreshSetup()
        }
        updatePill()
        if screenWoke, FaceUnlockSettings.current.scanOnWake { startUnlockScan() }
    }

    /// The verdict for a scan right now. With `checkingWindowServer`, it reads the lock from the window
    /// server itself instead of the last notification.
    private func verdict(_ settings: FaceUnlockSettings, checkingWindowServer: Bool = false) -> UnlockVerdict {
        let locked = checkingWindowServer ? LockStateMonitor.sessionIsLocked() : lock.isLocked
        return settings.policy.verdict(UnlockConditions(
            missing: setup.missing, isEnabled: settings.isEnabled, userUnlockedSinceLaunch: userUnlockedSinceLaunch,
            lockedSince: locked ? lockSession?.since : nil, failedScans: lockSession?.failedScans ?? 0, now: .now))
    }

    private func updatePill() {
        let settings = FaceUnlockSettings.current
        let verdict = verdict(settings)
        pillTimer?.cancel()
        guard let state = PillState(phase: phase, verdict: verdict, liveness: settings.liveness) else {
            log.info("Pill hidden: \(String(describing: verdict), privacy: .public)")
            pill.hide()
            return
        }
        let attached = pill.show(state)
        log.info("Pill \(String(describing: state), privacy: .public), on the lock screen: \(attached, privacy: .public)")
        // Look again when a failure has been on screen long enough, or when the unlock window closes.
        let failureShown: Duration? = if case .failed = phase { .seconds(3) } else { nil }
        let windowLeft = lockSession.map { Duration.seconds(Double(settings.windowMinutes * 60) - Date.now.timeIntervalSince($0.since)) }
        guard let wait = [failureShown, windowLeft].compactMap({ $0 }).min(), wait > .zero else { return }
        pillTimer = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled, let self else { return }
            if case .failed = phase { phase = .idle }
            updatePill()
        }
    }

    private func startUnlockScan() {
        switch phase {
        case .idle, .failed: break
        case .scanning, .matched, .typing, .done: return
        }
        let settings = FaceUnlockSettings.current
        guard verdict(settings) == .allowed, let template else {
            updatePill()
            return
        }
        phase = .scanning(started: .now)
        updatePill()
        scanTask = Task { [weak self] in
            guard let self else { return }
            let outcome = await scan(template, settings: settings)
            guard !Task.isCancelled else { return }
            log.notice("Unlock scan: \(String(describing: outcome), privacy: .public)")
            switch outcome {
            case .success(let score): await unlock(matching: score)
            case .failure(let failure): fail(failure)
            }
        }
    }

    private func unlock(matching score: Float) async {
        phase = .matched(score: score)
        updatePill()
        // The scan took seconds. Check every safeguard again, against the window server's own lock flag.
        refreshSetup()
        let recheck = verdict(.current, checkingWindowServer: true)
        guard recheck == .allowed else {
            log.notice("Matched, then the safeguards said \(String(describing: recheck), privacy: .public)")
            return fail(.interrupted)
        }
        guard let password = await readPassword() else { return fail(.passwordUnavailable) }
        guard !Task.isCancelled else { return }
        phase = .typing
        updatePill()
        let typed = await KeystrokeTyper.post(KeystrokePlan.unlock(typing: password),
                                              whileLocked: LockStateMonitor.sessionIsLocked)
        log.notice("Typing the saved password \(typed ? "finished" : "stopped early", privacy: .public)")
        guard typed else { return fail(.interrupted) }
        let stayedLocked = await staysLocked(for: .seconds(5))
        // Cancelled means the Mac unlocked and `lockChanged` has already reset the phase.
        guard !Task.isCancelled else { return }
        guard stayedLocked else {
            phase = .done
            updatePill()
            return
        }
        forgetPassword(because: "Face Unlock typed your saved password and your Mac stayed locked, so Mentra "
                       + "forgot it. Save your login password again.")
        fail(.passwordRejected)
    }

    private func fail(_ failure: ScanFailure) {
        guard !Task.isCancelled, lockSession != nil else { return }
        lockSession?.failedScans += 1
        phase = .failed(failure)
        updatePill()
    }

    private func endScan() {
        scanTask?.cancel()
        scanTask = nil
        phase = .idle
        updatePill()
    }

    /// Whether the Mac is still locked `timeout` after Return. A cancelled wait means the lock went away.
    private func staysLocked(for timeout: Duration) async -> Bool {
        let end = ContinuousClock.now + timeout
        while ContinuousClock.now < end {
            guard LockStateMonitor.sessionIsLocked(), !Task.isCancelled else { return false }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return LockStateMonitor.sessionIsLocked()
    }

    // MARK: Scanning

    /// Turns the camera on, matches frames against `template` until the rule accepts one or the scan time
    /// runs out, then turns the camera off. `progress` sees the evidence after each frame that did not match.
    /// A camera that started but delivered no frame counts as unavailable, not as a scan that saw no face.
    private func scan(_ template: FaceTemplate, settings: FaceUnlockSettings,
                      progress: (ScanEvidence) -> Void = { _ in }) async -> Result<Float, ScanFailure> {
        guard let analyzer = await loadAnalyzer() else {
            log.error("The face model didn't load")
            return .failure(.cameraUnavailable)
        }
        let camera = FaceCamera(analyzer: analyzer)
        do { try camera.start() } catch {
            log.error("The camera didn't start: \(String(describing: error), privacy: .public)")
            return .failure(.cameraUnavailable)
        }
        let deadline = Task {
            try? await Task.sleep(for: .seconds(settings.scanSeconds))
            camera.stop()
        }
        defer {
            deadline.cancel()
            camera.stop()
        }
        var evidence = ScanEvidence(threshold: settings.threshold, liveness: settings.liveness)
        var sawFrame = false
        for await reading in camera.readings {
            sawFrame = true
            let frame = FrameObservation(reading, against: template)
            log.debug("Frame \(String(describing: frame), privacy: .public)")
            if let score = evidence.add(frame) { return .success(score) }
            progress(evidence)
        }
        if Task.isCancelled { return .failure(.interrupted) }
        return .failure(sawFrame ? evidence.failure : .cameraUnavailable)
    }

    /// Loads SFace off the main thread the first time a scan or enrollment needs it.
    func loadAnalyzer() async -> FaceAnalyzer? {
        if let analyzer { return analyzer }
        guard let url = FaceEmbedder.bundledModelURL else { return nil }
        analyzer = await Task.detached { try? FaceAnalyzer(modelURL: url) }.value
        return analyzer
    }

    /// Scans now and reports the score without typing anything. It also reads the saved password once,
    /// so that after a rebuild macOS asks for keychain access here rather than at the lock screen.
    func runTest() {
        guard testTask == nil, let template else { return }
        test = .scanning(bestScore: nil)
        testTask = Task { [weak self] in
            guard let self else { return }
            defer { testTask = nil }
            var bestScore: Float?
            let outcome = await scan(template, settings: .current) { evidence in
                bestScore = evidence.bestScore
                self.test = .scanning(bestScore: bestScore)
            }
            guard !Task.isCancelled else {
                test = .idle
                return
            }
            log.notice("Test: \(String(describing: outcome), privacy: .public), best score \(String(describing: bestScore), privacy: .public)")
            var readable: Bool?
            if setup.hasPassword { readable = await readPassword() != nil }
            test = .finished(outcome, bestScore: (try? outcome.get()) ?? bestScore, passwordReadable: readable)
        }
    }

    // MARK: Keychain

    /// Reads the enrolled face off the main thread: after a rebuild, macOS may ask whether this build may read it.
    private func loadFace() {
        refreshSetup()
        guard keychain.contains(.faces) else { return }
        let keychain = keychain
        Task { [weak self] in
            let data = await Task.detached { try? keychain.data(for: .faces) }.value
            self?.template = data.flatMap(FaceTemplate.decode)
            self?.refreshSetup()
        }
    }

    func saveFace(_ template: FaceTemplate) throws {
        try keychain.save(try template.encoded(), for: .faces)
        self.template = template
        refreshSetup()
    }

    /// Checks `password` against the user's account first, so a typo is never saved and typed later.
    func savePassword(_ password: String) async -> PasswordSaveOutcome {
        do {
            try await Task.detached { try LoginPassword.verify(password) }.value
            try keychain.save(Data(password.utf8), for: .password)
        } catch LoginPassword.CheckError.incorrect {
            return .incorrect
        } catch LoginPassword.CheckError.unavailable(let reason) {
            return .failed(reason)
        } catch {
            return .failed(String(describing: error))
        }
        notice = nil
        refreshSetup()
        return .saved
    }

    func forgetFaceAndPassword() {
        try? keychain.delete(.faces)
        template = nil
        forgetPassword(because: nil)
        Prefs.set(Prefs.faceUnlockEnabled, false)
    }

    private func forgetPassword(because reason: String?) {
        try? keychain.delete(.password)
        notice = reason
        refreshSetup()
    }

    /// The saved password, or nil if there is none or the keychain does not answer within 3 seconds. At the
    /// lock screen nobody can answer a keychain prompt, so the read would otherwise wait for ever.
    private func readPassword() async -> String? {
        let keychain = keychain
        return await withCheckedContinuation { continuation in
            let answer = FirstAnswer(continuation)
            DispatchQueue.global(qos: .userInitiated).async {
                answer.give((try? keychain.data(for: .password)).flatMap { String(data: $0, encoding: .utf8) })
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 3) { answer.give(nil) }
        }
    }

    // MARK: Permissions

    func requestCameraAccess() {
        AVCaptureDevice.requestAccess(for: .video) { _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self.refreshSetup() } }
        }
    }
}

private struct LockSession {
    let since: Date
    var failedScans = 0
}

/// Resumes a continuation with whichever answer comes first and ignores the rest.
private final class FirstAnswer<Value>: @unchecked Sendable {
    private var continuation: CheckedContinuation<Value, Never>?
    private let lock = NSLock()

    init(_ continuation: CheckedContinuation<Value, Never>) {
        self.continuation = continuation
    }

    func give(_ value: Value) {
        lock.lock()
        let continuation = continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(returning: value)
    }
}

#if DEBUG
extension FaceUnlockService {
    /// A service in a given state that never reads the keychain or starts the camera, for rendering the settings pane.
    static func preview(setup: FaceUnlockSetup, userUnlockedSinceLaunch: Bool = true, test: FaceTest = .idle,
                        notice: String? = nil) -> FaceUnlockService {
        let service = FaceUnlockService(lock: LockStateMonitor())
        service.setup = setup
        service.userUnlockedSinceLaunch = userUnlockedSinceLaunch
        service.test = test
        service.notice = notice
        return service
    }
}
#endif
