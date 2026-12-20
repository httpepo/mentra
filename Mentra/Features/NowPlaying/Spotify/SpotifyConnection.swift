import AppKit
import Observation

/// The user's Spotify account, connected through their own Spotify app, and Spotify's queue, which the Web API reads.
@MainActor
@Observable
final class SpotifyConnection {
    enum State: Equatable {
        /// The keychain has not been read yet.
        case unread
        /// `problem` says why the last attempt failed or why the connection ended.
        case notConnected(problem: SpotifyProblem?)
        /// The browser shows Spotify's consent page, and Mentra listens for the answer.
        case connecting
        /// `problem` is the last request's failure, until a request works again.
        case connected(SpotifyTokens, problem: SpotifyProblem?)
    }

    /// The Web API reads Spotify's queue but cannot remove or reorder its songs, so a queued song can only be played.
    static let abilities: QueueAbilities = .play
    /// How many songs at the top of the queue get their covers downloaded.
    static let coveredSongs = 12

    private(set) var state: State = .unread
    /// Runs when an account connects or disconnects, so the island's queue follows at once.
    @ObservationIgnored var onConnectionChange: (@MainActor () -> Void)?

    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var attempt: Task<Void, Never>?
    @ObservationIgnored private var refreshing: Task<SpotifyTokens, Error>?
    /// The last queue Spotify sent, returned while a read fails.
    @ObservationIgnored private var lastQueue: UpNext?
    /// Set by a 429. No queue request goes out before it.
    @ObservationIgnored private var quietUntil: Date?
    /// Covers downloaded this session, by URL.
    @ObservationIgnored private var covers: [URL: Artwork] = [:]
    /// The cover URL of each song in the last queue read.
    @ObservationIgnored private var coverURLs: [QueueItemID: URL] = [:]
    @ObservationIgnored private let vault = TokenVault()
    @ObservationIgnored private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        return URLSession(configuration: configuration)
    }()

    /// Reads the tokens from the keychain once. Music settings calls this when it shows the connection, and the
    /// queue does before its first read.
    func loadIfNeeded() async {
        if loading == nil {
            loading = Task {
                let tokens = await vault.read()
                if state == .unread { state = tokens.map { .connected($0, problem: nil) } ?? .notConnected(problem: nil) }
            }
        }
        await loading?.value
    }

    /// Opens Spotify's consent page in the browser and waits for its answer on the redirect URI.
    func connect(clientID: SpotifyClientID) {
        attempt?.cancel()
        state = .connecting
        attempt = Task {
            do {
                let tokens = try await authorize(clientID)
                try Task.checkCancellation()
                state = .connected(tokens, problem: nil)
                await vault.save(tokens)
                onConnectionChange?()
            } catch let error where !Task.isCancelled {
                state = .notConnected(problem: error as? SpotifyProblem ?? .unavailable)
            } catch {}
        }
    }

    func cancelConnecting() {
        attempt?.cancel()
        attempt = nil
        if state == .connecting { state = .notConnected(problem: nil) }
    }

    /// Forgets the account and its queue.
    func disconnect() {
        end(problem: nil)
    }

    /// Spotify's queue after the song titled `title`, or nil while no account is connected. Spotify can still report
    /// the previous song for a moment after a change, so then it asks twice more, 1.5 seconds apart. While a read
    /// fails, and while Spotify asks Mentra to wait, it returns the last queue it read.
    func queue(playing title: String) async -> UpNext? {
        await loadIfNeeded()
        guard case .connected = state else { return nil }
        if let quietUntil, quietUntil > .now { return lastQueue }
        do {
            var read = try await readQueue()
            var retries = 2
            while retries > 0, let playing = read.playing, CatalogMatch.normalized(playing) != CatalogMatch.normalized(title) {
                retries -= 1
                try await Task.sleep(for: .seconds(1.5))
                read = try await readQueue()
            }
            guard case .connected = state else { return nil }
            coverURLs = Dictionary(read.entries.compactMap { entry in entry.image.map { (entry.item.id, $0) } },
                                   uniquingKeysWith: { first, _ in first })
            let queue = UpNext(items: read.entries.map { entry in
                var item = entry.item
                item.artwork = entry.image.flatMap { covers[$0] }
                return item
            }, abilities: Self.abilities)
            lastQueue = queue
            if case .connected(let tokens, _?) = state { state = .connected(tokens, problem: nil) }
            return queue
        } catch {
            if !Task.isCancelled { report(error) }
            if case .connected = state { return lastQueue }
            return nil
        }
    }

    /// The queue with the covers of its first songs, downloaded once a session and kept by URL. The covers arrive
    /// after the queue, so the island shows the songs without waiting for them.
    func addingCovers(to queue: UpNext) async -> UpNext {
        let wanted = Set(queue.items.prefix(Self.coveredSongs).compactMap { coverURLs[$0.id] }.filter { covers[$0] == nil })
        let session = session
        let downloads = await withTaskGroup(of: (URL, Data?).self) { group in
            for url in wanted { group.addTask { (url, try? await session.data(from: url).0) } }
            var found: [URL: Data] = [:]
            for await (url, data) in group { found[url] = data }
            return found
        }
        for (url, data) in downloads { covers[url] = Artwork(data: data) }
        var covered = queue
        for index in covered.items.indices where covered.items[index].artwork == nil {
            covered.items[index].artwork = coverURLs[covered.items[index].id].flatMap { covers[$0] }
        }
        return covered
    }

    /// Listens on the redirect URI, sends the browser to Spotify once it listens, and trades the answer for tokens.
    private func authorize(_ clientID: SpotifyClientID) async throws -> SpotifyTokens {
        let pkce = PKCE()
        let expected = SpotifyAuth.randomState()
        let page = SpotifyAuth.authorizeURL(clientID: clientID, challenge: pkce.challenge, state: expected)
        let redirect = try await SpotifyAuth.receiveRedirect(state: expected) {
            DispatchQueue.main.async { NSWorkspace.shared.open(page) }
        }
        switch redirect {
        case .code(let code):
            return try await SpotifyAPI.tokens(exchanging: code, verifier: pkce.verifier, clientID: clientID, session: session)
        case .error(let error):
            throw SpotifyProblem.authorization(error)
        }
    }

    private func readQueue() async throws -> SpotifyQueue {
        try await authorized { [session] token in try await SpotifyAPI.queue(accessToken: token, session: session) }
    }

    /// Runs `request` with an access token that is not about to expire, and once more with a refreshed one when
    /// Spotify answers 401 anyway.
    private func authorized<Value>(_ request: (String) async throws -> Value) async throws -> Value {
        guard case .connected(var tokens, _) = state else { throw CancellationError() }
        if tokens.expires.timeIntervalSinceNow < 60 { tokens = try await refreshed(tokens) }
        do {
            return try await request(tokens.accessToken)
        } catch SpotifyProblem.refused(status: 401, message: _) {
            return try await request(refreshed(tokens).accessToken)
        }
    }

    /// Refreshes the tokens, or joins the refresh under way. Spotify can replace the refresh token, and a second
    /// refresh with the old one would fail as if the user had removed Mentra's access.
    private func refreshed(_ stale: SpotifyTokens) async throws -> SpotifyTokens {
        if let refreshing { return try await refreshing.value }
        let session = session
        let refresh = Task { try await SpotifyAPI.tokens(refreshing: stale, session: session) }
        refreshing = refresh
        defer { refreshing = nil }
        do {
            let fresh = try await refresh.value
            guard case .connected(let current, let problem) = state, current.refreshToken == stale.refreshToken else {
                throw CancellationError()
            }
            state = .connected(fresh, problem: problem)
            await vault.save(fresh)
            return fresh
        } catch SpotifyProblem.grantRejected {
            if case .connected(let current, _) = state, current.refreshToken == stale.refreshToken {
                end(problem: .grantRejected)
            }
            throw SpotifyProblem.grantRejected
        }
    }

    /// Shows a failed request's problem in Music settings until a request works again, and holds back requests for
    /// as long as a 429 asks.
    private func report(_ error: Error) {
        let problem = error as? SpotifyProblem ?? .unavailable
        if case .rateLimited(let seconds) = problem { quietUntil = .now + seconds }
        if case .connected(let tokens, _) = state { state = .connected(tokens, problem: problem) }
    }

    private func end(problem: SpotifyProblem?) {
        attempt?.cancel()
        attempt = nil
        state = .notConnected(problem: problem)
        lastQueue = nil
        quietUntil = nil
        Task { await vault.delete() }
        onConnectionChange?()
    }
}

/// The tokens in the login keychain, read and written one at a time off the main actor, since reading the keychain
/// can wait on a system prompt.
private actor TokenVault {
    private let item = KeychainItem(service: "spotify", account: "tokens", label: "Mentra Spotify tokens")

    func read() -> SpotifyTokens? {
        item.read().flatMap { try? JSONDecoder().decode(SpotifyTokens.self, from: Data($0.utf8)) }
    }

    func save(_ tokens: SpotifyTokens) {
        guard let json = try? JSONEncoder().encode(tokens) else { return }
        item.save(String(decoding: json, as: UTF8.self))
    }

    func delete() {
        item.delete()
    }
}
