import AppKit
import Observation
import os

enum ScrobbleSource: String, PrefValue, CaseIterable, Identifiable {
    case music, musicAndSpotify, anyApp
    var id: Self { self }

    var title: String {
        switch self {
        case .music: "Music Only"
        case .musicAndSpotify: "Music and Spotify"
        case .anyApp: "Any App"
        }
    }

    func accepts(_ track: Track) -> Bool {
        switch self {
        case .music: track.bundleID == ScriptablePlayer.music.rawValue
        case .musicAndSpotify: track.bundleID == ScriptablePlayer.music.rawValue || track.bundleID == ScriptablePlayer.spotify.rawValue
        case .anyApp: true
        }
    }
}

extension Prefs {
    static let lastFMAPIKey = PrefKey("lastfm.apiKey", "")
    static let lastFMScrobbleFrom = PrefKey("lastfm.scrobbleFrom", ScrobbleSource.music)
}

enum LastFMConnection: Equatable {
    case notConnected
    case connecting
    case waitingForApproval(page: URL)
    case connected(LastFMAccount)
    case failed(String)
}

@MainActor
@Observable
final class LastFMService {
    private(set) var connection: LastFMConnection = .notConnected
    private(set) var pending: [Scrobble] = []

    private let nowPlaying: NowPlayingService
    @ObservationIgnored private var tracker = ScrobbleTracker()
    @ObservationIgnored private var source = Prefs.get(Prefs.lastFMScrobbleFrom)
    @ObservationIgnored private var started = false
    @ObservationIgnored private var defaultsObserver: NSObjectProtocol?
    @ObservationIgnored private var approval: Task<Void, Never>?
    @ObservationIgnored private var wakeUp: Task<Void, Never>?
    @ObservationIgnored private var sending: Task<Void, Never>?
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored private var keychainChange: Task<Void, Never>?
    @ObservationIgnored private let session = URLSession(configuration: .ephemeral)

    private static let approvalTime: Duration = .seconds(120)
    private static let approvalInterval: Duration = .seconds(3)
    private static let retryInterval: Duration = .seconds(60)

    init(nowPlaying: NowPlayingService) {
        self.nowPlaying = nowPlaying
    }

    func start() {
        guard !started else { return }
        started = true
        followNowPlaying()
        defaultsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                                                  object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.preferencesChanged() }
        }
        Task {
            let stored = await Task.detached { accountItem.read() }.value
            guard connection == .notConnected, let account = Self.account(from: stored) else { return }
            becomeConnected(account)
        }
    }

    func connect(_ app: LastFMApp) {
        approval?.cancel()
        connection = .connecting
        approval = Task {
            let outcome = await authorize(app)
            guard !Task.isCancelled else { return }
            approval = nil
            if case .connected(let account) = outcome {
                save(account)
                becomeConnected(account)
            } else {
                connection = outcome
            }
        }
    }

    func cancelConnecting() {
        approval?.cancel()
        approval = nil
        connection = .notConnected
    }

    func disconnect() {
        stopWork()
        cancelConnecting()
        pending = []
        changeKeychain { accountItem.delete() }
    }

    private func authorize(_ app: LastFMApp) async -> LastFMConnection {
        do {
            let token = try await call(LastFMAPI.getToken(app), LastFMAPI.parseToken)
            try Task.checkCancellation()
            let page = LastFMAPI.approvalPage(token: token, app: app)
            connection = .waitingForApproval(page: page)
            NSWorkspace.shared.open(page)
            let deadline = ContinuousClock.now + Self.approvalTime
            var lastFailure: String?
            while ContinuousClock.now < deadline {
                try await Task.sleep(for: Self.approvalInterval)
                do {
                    switch try await call(LastFMAPI.getSession(token: token, app: app), LastFMAPI.parseSession) {
                    case .approved(let session): return .connected(LastFMAccount(app: app, session: session))
                    case .waiting: lastFailure = nil
                    }
                } catch LastFMFailure.temporary(let reason) {
                    lastFailure = reason
                }
            }
            return .failed(lastFailure ?? "Last.fm did not report an approval within two minutes. Connect again to try once more.")
        } catch let failure as LastFMFailure {
            lastFMLog.error("Connecting failed: \(failure.message, privacy: .public)")
            return .failed(failure.message)
        } catch is CancellationError {
            return .notConnected
        } catch {
            lastFMLog.error("Connecting failed: \(String(describing: error), privacy: .public)")
            return .failed(error.localizedDescription)
        }
    }

    private func becomeConnected(_ account: LastFMAccount) {
        connection = .connected(account)
        tracker = ScrobbleTracker()
        feed()
        flush()
    }

    private func sessionEnded(_ account: LastFMAccount) {
        guard connection == .connected(account) else { return }
        stopWork()
        connection = .failed(LastFMFailure.invalidSession.message)
        changeKeychain { accountItem.delete() }
    }

    private func stopWork() {
        for task in [wakeUp, sending, retry] { task?.cancel() }
        wakeUp = nil
        sending = nil
        retry = nil
    }

    private func save(_ account: LastFMAccount) {
        Prefs.set(Prefs.lastFMAPIKey, account.app.key)
        let stored = StoredAccount(name: account.session.name, sessionKey: account.session.key, secret: account.app.secret)
        guard let json = try? JSONEncoder().encode(stored) else { return }
        let text = String(decoding: json, as: UTF8.self)
        changeKeychain { accountItem.save(text) }
    }

    private static func account(from stored: String?) -> LastFMAccount? {
        guard let stored, let saved = try? JSONDecoder().decode(StoredAccount.self, from: Data(stored.utf8)),
              let app = LastFMApp(key: Prefs.get(Prefs.lastFMAPIKey), secret: saved.secret) else { return nil }
        return LastFMAccount(app: app, session: LastFMSession(name: saved.name, key: saved.sessionKey))
    }

    private func changeKeychain(_ change: @escaping @Sendable () -> Void) {
        let previous = keychainChange
        keychainChange = Task.detached {
            await previous?.value
            change()
        }
    }

    private func followNowPlaying() {
        withObservationTracking {
            _ = nowPlaying.playback
        } onChange: { [weak self] in
            Task { @MainActor in self?.followNowPlaying() }
        }
        feed()
    }

    private func preferencesChanged() {
        let current = Prefs.get(Prefs.lastFMScrobbleFrom)
        guard current != source else { return }
        source = current
        feed()
    }

    private func feed() {
        wakeUp?.cancel()
        wakeUp = nil
        guard case .connected(let account) = connection else { return }
        let playback = nowPlaying.playback
        let shown = playback.track.map(source.accepts) == true ? playback : .stopped
        let uptime = ProcessInfo.processInfo.systemUptime
        for event in tracker.observe(shown, at: .now, uptime: uptime) {
            switch event {
            case .nowPlaying(let track):
                announce(track, to: account)
            case .scrobble(let track, let startedAt):
                pending.append(Scrobble(track: track, startedAt: startedAt))
                flush()
            }
        }
        guard let due = tracker.scrobbleDue else { return }
        wakeUp = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(due - uptime, 0) + 0.05), clock: .suspending)
            guard !Task.isCancelled else { return }
            self?.feed()
        }
    }

    private func announce(_ track: ScrobbleTrack, to account: LastFMAccount) {
        Task {
            do {
                try await call(LastFMAPI.updateNowPlaying(track, account: account), LastFMAPI.parseNowPlaying)
            } catch {
                lastFMLog.error("Now playing failed: \(String(describing: error), privacy: .public)")
                if error as? LastFMFailure == .invalidSession { sessionEnded(account) }
            }
        }
    }

    private func flush() {
        guard sending == nil, case .connected(let account) = connection, !pending.isEmpty else { return }
        retry?.cancel()
        retry = nil
        let batch = Array(pending.prefix(LastFMAPI.batchLimit))
        sending = Task {
            let outcome: Result<ScrobbleReceipt, LastFMFailure>
            do {
                outcome = .success(try await call(LastFMAPI.scrobble(batch, account: account), LastFMAPI.parseScrobbles))
            } catch {
                outcome = .failure(error as? LastFMFailure ?? .temporary(String(describing: error)))
            }
            guard !Task.isCancelled else { return }
            sending = nil
            switch outcome {
            case .success(let receipt):
                lastFMLog.info("Last.fm accepted \(receipt.accepted) scrobbles and ignored \(receipt.ignored)")
                drop(batch)
                flush()
            case .failure(.temporary(let reason)):
                lastFMLog.error("Scrobbling failed for now: \(reason, privacy: .public)")
                scheduleRetry()
            case .failure(.invalidSession):
                sessionEnded(account)
            case .failure(.rejected(let code, let message)):
                lastFMLog.error("Last.fm refused \(batch.count) scrobbles, error \(code): \(message, privacy: .public)")
                drop(batch)
                flush()
            }
        }
    }

    private func drop(_ batch: [Scrobble]) {
        if pending.starts(with: batch) { pending.removeFirst(batch.count) }
    }

    private func scheduleRetry() {
        retry = Task { [weak self] in
            try? await Task.sleep(for: Self.retryInterval)
            guard !Task.isCancelled else { return }
            self?.retry = nil
            self?.flush()
        }
    }

    private func call<Value>(_ request: URLRequest, _ parse: (Data) throws -> Value) async throws -> Value {
        let data: Data
        do {
            (data, _) = try await session.data(for: request)
        } catch {
            throw LastFMFailure.temporary("Mentra could not reach Last.fm.")
        }
        return try parse(data)
    }
}

private struct StoredAccount: Codable {
    var name: String
    var sessionKey: String
    var secret: String
}

private let accountItem = KeychainItem(service: "lastfm", account: "account", label: "Mentra Last.fm account")

private let lastFMLog = Logger(subsystem: "app.mentra.Mentra", category: "lastfm")
