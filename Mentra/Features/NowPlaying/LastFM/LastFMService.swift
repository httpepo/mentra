import AppKit
import Observation
import os

/// Which apps' songs Mentra scrobbles.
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
    /// The API key of the user's own Last.fm API account. The shared secret and the session are in the keychain.
    static let lastFMAPIKey = PrefKey("lastfm.apiKey", "")
    static let lastFMScrobbleFrom = PrefKey("lastfm.scrobbleFrom", ScrobbleSource.music)
}

/// Whether Mentra is connected to a Last.fm account, as Music settings shows it.
enum LastFMConnection: Equatable {
    case notConnected
    /// Asking Last.fm for a token, before the approval page opens.
    case connecting
    /// Waiting for the user to approve Mentra on `page`, which the browser opened.
    case waitingForApproval(page: URL)
    case connected(LastFMAccount)
    /// Connecting failed, or Last.fm stopped accepting the session, for the reason given.
    case failed(String)
}

/// Tells the user's Last.fm account what plays: each song as it starts (track.updateNowPlaying), and each song once
/// it has played long enough (track.scrobble), from the apps chosen in Scrobble From. Sends nothing until an account
/// is connected. Scrobbles Last.fm cannot take for now wait in memory and go out with the next call that works.
@MainActor
@Observable
final class LastFMService {
    private(set) var connection: LastFMConnection = .notConnected
    /// Scrobbles Last.fm has not taken yet, oldest first.
    private(set) var pending: [Scrobble] = []

    private let nowPlaying: NowPlayingService
    @ObservationIgnored private var tracker = ScrobbleTracker()
    @ObservationIgnored private var source = Prefs.get(Prefs.lastFMScrobbleFrom)
    @ObservationIgnored private var started = false
    @ObservationIgnored private var defaultsObserver: NSObjectProtocol?
    @ObservationIgnored private var approval: Task<Void, Never>?
    /// Feeds the tracker again when the playing song falls due.
    @ObservationIgnored private var wakeUp: Task<Void, Never>?
    /// The track.scrobble call under way. One call at a time keeps the scrobbles in order.
    @ObservationIgnored private var sending: Task<Void, Never>?
    @ObservationIgnored private var retry: Task<Void, Never>?
    /// The latest keychain change. Each change waits for the one before, so a disconnect cannot undo a later connect.
    @ObservationIgnored private var keychainChange: Task<Void, Never>?
    @ObservationIgnored private let session = URLSession(configuration: .ephemeral)

    /// How long the user has to approve the connection, and how often Last.fm is asked whether they did.
    private static let approvalTime: Duration = .seconds(120)
    private static let approvalInterval: Duration = .seconds(3)
    /// How long scrobbles wait after a temporary failure before they are sent again.
    private static let retryInterval: Duration = .seconds(60)

    /// Follows `nowPlaying` for the songs to report.
    init(nowPlaying: NowPlayingService) {
        self.nowPlaying = nowPlaying
    }

    /// Starts following playback, and connects the account saved in an earlier session, if any.
    func start() {
        guard !started else { return }
        started = true
        followNowPlaying()
        defaultsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                                                  object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.preferencesChanged() }
        }
        Task {
            // Reading the keychain can wait on a system prompt, so it runs off the main actor.
            let stored = await Task.detached { accountItem.read() }.value
            guard connection == .notConnected, let account = Self.account(from: stored) else { return }
            becomeConnected(account)
        }
    }

    // MARK: Account

    /// Connects the account the user approves in the browser, by Last.fm's desktop authentication: a token, the
    /// approval page for it, then a question to Last.fm every few seconds, for about two minutes, whether the user
    /// approved it.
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

    /// Forgets the account: its session and shared secret leave the keychain, and unsent scrobbles are dropped.
    func disconnect() {
        stopWork()
        cancelConnecting()
        pending = []
        changeKeychain { accountItem.delete() }
    }

    /// Runs desktop authentication and returns the connection it ends in: connected, or failed with the reason.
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
                    // Offline for a moment, or Last.fm busy: the next poll asks again.
                    lastFailure = reason
                }
            }
            return .failed(lastFailure ?? "Last.fm did not report an approval within two minutes. Connect again to try once more.")
        } catch let failure as LastFMFailure {
            lastFMLog.error("Connecting failed: \(failure.message, privacy: .public)")
            return .failed(failure.message)
        } catch {
            // Cancelled, and the caller drops the outcome.
            return .notConnected
        }
    }

    private func becomeConnected(_ account: LastFMAccount) {
        connection = .connected(account)
        // A new tracker takes the song playing now as just started: announced at once, counted from now.
        tracker = ScrobbleTracker()
        feed()
        flush()
    }

    /// Last.fm no longer accepts the session, as when the user took Mentra's access away. The account leaves the
    /// keychain, and pending scrobbles stay, to go out once the user connects again.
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

    /// The saved account, when the keychain holds one and the API key it was made with is still set.
    private static func account(from stored: String?) -> LastFMAccount? {
        guard let stored, let saved = try? JSONDecoder().decode(StoredAccount.self, from: Data(stored.utf8)),
              let app = LastFMApp(key: Prefs.get(Prefs.lastFMAPIKey), secret: saved.secret) else { return nil }
        return LastFMAccount(app: app, session: LastFMSession(name: saved.name, key: saved.sessionKey))
    }

    /// Runs `change` off the main actor, since the keychain can wait on a system prompt, after the change before it.
    private func changeKeychain(_ change: @escaping @Sendable () -> Void) {
        let previous = keychainChange
        keychainChange = Task.detached {
            await previous?.value
            change()
        }
    }

    // MARK: Playback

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

    /// Shows the tracker the playback as it is now, sends what it reports, and looks again when the playing song
    /// falls due. A song from an app Scrobble From leaves out counts as nothing playing.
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
            // The suspending clock stops while the Mac sleeps, as the uptime the tracker counts does.
            try? await Task.sleep(for: .seconds(max(due - uptime, 0) + 0.05), clock: .suspending)
            guard !Task.isCancelled else { return }
            self?.feed()
        }
    }

    // MARK: Sending

    /// Sends track.updateNowPlaying. Last.fm asks that a failed one not be sent again.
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

    /// Sends the oldest pending scrobbles, up to 50 a call, until none is left or Last.fm cannot take them now.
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

    /// Removes a batch Last.fm answered for, unless a disconnect emptied the queue meanwhile.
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

    /// Sends `request` and reads Last.fm's answer with `parse`. Getting no answer, as when offline, is temporary.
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

/// The connected account as the keychain keeps it. Its API key is `Prefs.lastFMAPIKey`.
private struct StoredAccount: Codable {
    var name: String
    var sessionKey: String
    var secret: String
}

/// The connected account's session and shared secret, in the login keychain.
private let accountItem = KeychainItem(service: "lastfm", account: "account", label: "Mentra Last.fm account")

private let lastFMLog = Logger(subsystem: "app.mentra.Mentra", category: "lastfm")
