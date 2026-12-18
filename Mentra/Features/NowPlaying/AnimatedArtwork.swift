import Foundation
import MusicKit
import Observation
import os
import Security

/// How Mentra signs its Apple Music API requests.
enum AppleMusicRoute: Equatable {
    /// MusicKit signs them. That works only when Mentra is signed with a team whose App ID has the MusicKit
    /// App Service.
    case musicKit
    /// Each request carries the developer token saved in Music settings.
    case developerToken(DeveloperToken)
}

/// Whether Mentra can use the Apple Music API, as Music settings reports it.
enum AppleMusicAccess: Equatable {
    case checking
    case ready(AppleMusicRoute)
    /// MusicKit failed for the reason given, and no developer token is saved.
    case notSetUp(musicKitError: String)
    case tokenExpired(Date)
    /// Apple Music answered 401 or 403 to the saved token.
    case tokenRejected
    /// Apple Music could not be reached to check the token. The next song checks again.
    case unreachable
}

/// Whether macOS lets Mentra use Apple Music. MusicKit signs no request until it does.
enum AppleMusicPermission: Equatable {
    /// macOS has not asked yet. Allow Apple Music… in Music settings asks.
    case notAsked
    case allowed
    /// Turned off in Privacy & Security, where only the user can turn it back on.
    case denied
    /// A configuration profile or Screen Time blocks it, and the user cannot change that in Mentra.
    case restricted
}

extension AppleMusicPermission {
    /// Reads MusicKit's status into the cases Mentra acts on. A status a later macOS adds counts as allowed:
    /// trying MusicKit is harmless, since macOS refuses the request when it may not run, and Status then
    /// shows MusicKit's own reason.
    init(_ status: MusicAuthorization.Status) {
        switch status {
        case .notDetermined: self = .notAsked
        case .authorized: self = .allowed
        case .denied: self = .denied
        case .restricted: self = .restricted
        @unknown default: self = .allowed
        }
    }
}

/// The animated artwork for one song.
enum MotionArt: Equatable {
    case unavailable(Reason)
    case searching
    /// The catalog has no matching song, or its album has no motion artwork.
    case none
    /// An HLS stream of the album's motion artwork.
    case ready(URL)

    enum Reason: Equatable {
        case turnedOff
        /// No route works. `AnimatedArtwork.access` says why.
        case noAccess
        /// The last lookup failed, for example offline. The album's next song tries again.
        case lookupFailed
    }
}

/// Finds the motion artwork of the playing song's album through the Apple Music API. While the setting is off,
/// it sends nothing to Apple except the access check that Music settings shows.
@MainActor
@Observable
final class AnimatedArtwork {
    private(set) var access: AppleMusicAccess = .checking
    /// Whether macOS lets Mentra use Apple Music, as of the latest access check or request.
    private(set) var permission = AppleMusicPermission(MusicAuthorization.currentStatus)
    /// The token in the Keychain, as of the latest access check.
    private(set) var savedToken: DeveloperToken?
    private var isEnabled = Prefs.get(Prefs.animatedArtwork)
    private var cache = MotionArtCache(file: AnimatedArtwork.cacheFile)
    /// Lookups without a result yet: under way, or failed until the album's next song.
    private var attempts: [AlbumKey: Attempt] = [:]

    @ObservationIgnored private var followed: Track?
    @ObservationIgnored private var accessCheck: Task<AccessCheck, Never>?
    @ObservationIgnored private let storefront = AppleMusicAPI.storefront(for: .current)
    @ObservationIgnored private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        return URLSession(configuration: configuration)
    }()

    private enum Attempt {
        case searching, failed
    }

    func motionArt(for track: Track) -> MotionArt {
        guard isEnabled else { return .unavailable(.turnedOff) }
        switch access {
        case .checking:
            return .searching
        case .ready:
            guard let album = AlbumKey(track) else { return .none }
            switch cache.motion(for: album) {
            case .video(let url)?: return .ready(url)
            case .noVideo?: return .none
            case nil: return attempts[album] == .failed ? .unavailable(.lookupFailed) : .searching
            }
        case .notSetUp, .tokenExpired, .tokenRejected, .unreachable:
            return .unavailable(.noAccess)
        }
    }

    /// Follows the playing song. NowPlayingService calls this when the song or a music setting changes.
    func follow(_ track: Track?, enabled: Bool) {
        if enabled != isEnabled { isEnabled = enabled }
        followed = track
        if let album = track.flatMap({ AlbumKey($0) }), attempts[album] == .failed { attempts[album] = nil }
        Task { await lookUpFollowed() }
    }

    /// Runs the access check unless one ran this session and its answer still holds. A permission changed in
    /// System Settings since that check means the answer no longer holds. Neither does "not set up", because
    /// MusicKit can start working minutes after the App ID gets the MusicKit App Service.
    func checkAccessIfNeeded() {
        if AppleMusicPermission(MusicAuthorization.currentStatus) != permission { accessCheck = nil }
        if case .notSetUp = access { accessCheck = nil }
        guard accessCheck == nil else { return }
        Task {
            _ = await currentAccess()
            await lookUpFollowed()
        }
    }

    /// Asks macOS to let Mentra use Apple Music, then checks access again. macOS shows its prompt only while
    /// the permission has never been asked for.
    func askForAppleMusic() {
        Task {
            permission = AppleMusicPermission(await MusicAuthorization.request())
            restart()
        }
    }

    func saveToken(_ token: DeveloperToken) {
        Task {
            await Task.detached { TokenKeychain.save(token.raw) }.value
            restart()
        }
    }

    func removeToken() {
        Task {
            await Task.detached { TokenKeychain.delete() }.value
            restart()
        }
    }

    /// Checks access again after the token changed, then looks up the playing song, failed albums included.
    private func restart() {
        accessCheck = nil
        attempts = attempts.filter { $0.value == .searching }
        checkAccessIfNeeded()
    }

    private func lookUpFollowed() async {
        guard isEnabled, followed != nil, case .ready(let route) = await currentAccess(), isEnabled,
              let track = followed, let album = AlbumKey(track), cache.motion(for: album) == nil,
              attempts[album] == nil else { return }
        attempts[album] = .searching
        do {
            let motion = try await Self.findMotion(for: SongQuery(track), route: route, storefront: storefront,
                                                   session: session)
            attempts[album] = nil
            cache.record(motion, for: album)
        } catch {
            attempts[album] = .failed
            let reason = (error as? AppleMusicFailure).map { "\($0)" } ?? (error as? URLError).map { "URLError \($0.errorCode)" }
            NSLog("Mentra: animated artwork lookup failed: \(reason ?? "\(type(of: error))")")
            if error as? AppleMusicFailure == .rejected {
                // The route stopped working. Check again so settings show why; the album's next song retries.
                accessCheck = nil
                Task { _ = await currentAccess() }
            }
        }
    }

    /// The session's access check, run once and shared by every caller until a token change or a failure
    /// clears it.
    private func currentAccess() async -> AppleMusicAccess {
        if let accessCheck { return await accessCheck.value.access }
        access = .checking
        permission = AppleMusicPermission(MusicAuthorization.currentStatus)
        let session = session
        let permission = permission
        let check = Task { await Self.findAccess(session: session, permission: permission) }
        accessCheck = check
        let found = await check.value
        artworkLog.notice("Apple Music access \(found.access.logSummary, privacy: .public), permission \(String(describing: permission), privacy: .public)")
        if accessCheck == check {
            access = found.access
            savedToken = found.token
            if found.access == .unreachable { accessCheck = nil }
        }
        return found.access
    }

    private struct AccessCheck {
        var access: AppleMusicAccess
        var token: DeveloperToken?
    }

    /// Tries MusicKit first, since it needs no token, then the saved token. MusicKit is tried only once Apple Music
    /// is allowed, because until then it refuses every request. Each route is tested with the API's connectivity
    /// check. MusicKit sends nothing when it cannot get a developer token. This runs off the main actor, because
    /// reading the Keychain can wait on a system prompt.
    nonisolated private static func findAccess(session: URLSession, permission: AppleMusicPermission) async -> AccessCheck {
        let token = TokenKeychain.read().flatMap(DeveloperToken.init)
        var musicKitError = "Apple Music is not allowed for Mentra."
        if permission == .allowed {
            do {
                _ = try await MusicDataRequest(urlRequest: URLRequest(url: AppleMusicAPI.testURL)).response()
                return AccessCheck(access: .ready(.musicKit), token: token)
            } catch {
                musicKitError = (error as? LocalizedError)?.errorDescription ?? "\(error)"
            }
        }
        guard let token else { return AccessCheck(access: .notSetUp(musicKitError: musicKitError), token: nil) }
        guard token.expires > .now else { return AccessCheck(access: .tokenExpired(token.expires), token: token) }
        do {
            _ = try await fetch(AppleMusicAPI.testURL, via: .developerToken(token), session: session)
            return AccessCheck(access: .ready(.developerToken(token)), token: token)
        } catch AppleMusicFailure.rejected {
            return AccessCheck(access: .tokenRejected, token: token)
        } catch {
            return AccessCheck(access: .unreachable, token: token)
        }
    }

    /// Searches the catalog for the song, then reads the motion artwork of the album it matched.
    nonisolated private static func findMotion(for song: SongQuery, route: AppleMusicRoute, storefront: String,
                                               session: URLSession) async throws -> AlbumMotion {
        let songs = try AppleMusicAPI.parseSearch(
            await fetch(AppleMusicAPI.searchURL(for: song, storefront: storefront), via: route, session: session))
        guard let match = CatalogMatch.bestSong(for: song, among: songs) else {
            artworkLog.info("Lookup: none of \(songs.count, privacy: .public) catalog songs is the playing one")
            return .noVideo
        }
        let albums = try AppleMusicAPI.parseAlbums(
            await fetch(AppleMusicAPI.albumsURL(forSong: match.id, storefront: storefront), via: route, session: session))
        let album = CatalogMatch.album(for: song, among: albums)
        artworkLog.info("Lookup: song \(match.id, privacy: .public) on \(albums.count, privacy: .public) albums, motion video \(album?.motionVideo != nil, privacy: .public)")
        return album?.motionVideo.map(AlbumMotion.video) ?? .noVideo
    }

    nonisolated private static func fetch(_ url: URL, via route: AppleMusicRoute, session: URLSession) async throws -> Data {
        switch route {
        case .musicKit:
            do {
                return try await MusicDataRequest(urlRequest: URLRequest(url: url)).response().data
            } catch let error as MusicDataRequest.Error {
                throw AppleMusicFailure(status: error.status)
            } catch is MusicTokenRequestError {
                throw AppleMusicFailure.rejected
            }
        case .developerToken(let token):
            var request = URLRequest(url: url)
            request.setValue("Bearer \(token.raw)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await session.data(for: request)
            return try AppleMusicAPI.validate(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
        }
    }

    private static let cacheFile = URL.cachesDirectory
        .appending(path: Bundle.main.bundleIdentifier ?? "app.mentra.Mentra", directoryHint: .isDirectory)
        .appending(path: "motion-artwork.json", directoryHint: .notDirectory)
}

private let artworkLog = Logger(subsystem: "app.mentra.Mentra", category: "artwork")

#if DEBUG
extension AnimatedArtwork {
    /// Looks up `song` the way a playing song is looked up, logs what it found, and writes Apple's raw answers to
    /// `folder`, for checking the parsers against what the API really returns.
    func debugLookUp(_ song: SongQuery, writingTo folder: URL) {
        Task {
            guard case .ready(let route) = await currentAccess() else {
                return artworkLog.notice("Debug lookup: Apple Music is not ready")
            }
            do {
                let search = try await Self.fetch(AppleMusicAPI.searchURL(for: song, storefront: storefront), via: route,
                                                  session: session)
                try search.write(to: folder.appending(path: "search.json"))
                let songs = try AppleMusicAPI.parseSearch(search)
                guard let match = CatalogMatch.bestSong(for: song, among: songs) else {
                    return artworkLog.notice("Debug lookup: no match among \(songs.count, privacy: .public) songs")
                }
                let albums = try await Self.fetch(AppleMusicAPI.albumsURL(forSong: match.id, storefront: storefront),
                                                  via: route, session: session)
                try albums.write(to: folder.appending(path: "albums.json"))
                let video = CatalogMatch.album(for: song, among: try AppleMusicAPI.parseAlbums(albums))?.motionVideo
                artworkLog.notice("Debug lookup: storefront \(self.storefront, privacy: .public), video \(video?.absoluteString ?? "none", privacy: .public)")
            } catch {
                artworkLog.notice("Debug lookup failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// Fetches `path` from the Apple Music API through the working route and writes the raw answer to `file`.
    func debugFetch(_ path: String, writingTo file: URL) {
        Task {
            guard case .ready(let route) = await currentAccess(),
                  let url = URL(string: "https://api.music.apple.com" + path) else {
                return artworkLog.notice("Debug fetch: Apple Music is not ready, or the path is not a URL")
            }
            do {
                try await Self.fetch(url, via: route, session: session).write(to: file)
                artworkLog.notice("Debug fetch: wrote \(file.lastPathComponent, privacy: .public)")
            } catch {
                artworkLog.notice("Debug fetch of \(file.lastPathComponent, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            }
        }
    }
}
#endif

/// The developer token in the login keychain. A locally signed Mentra cannot use the data protection keychain,
/// which needs a team, so the token lives in the file-based keychain, readable by Mentra.
private enum TokenKeychain {
    private static var item: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword,
         kSecAttrService: "\(Bundle.main.bundleIdentifier ?? "app.mentra.Mentra").apple-music",
         kSecAttrAccount: "developer-token"]
    }

    static func read() -> String? {
        var query = item
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status != errSecSuccess, status != errSecItemNotFound { NSLog("Mentra: reading the developer token failed: \(status)") }
        return (result as? Data).flatMap { String(data: $0, encoding: .utf8) }
    }

    static func save(_ token: String) {
        let data = Data(token.utf8)
        var status = SecItemUpdate(item as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = item
            add[kSecValueData] = data
            add[kSecAttrLabel] = "Mentra Apple Music developer token"
            status = SecItemAdd(add as CFDictionary, nil)
        }
        if status != errSecSuccess { NSLog("Mentra: saving the developer token failed: \(status)") }
    }

    static func delete() {
        let status = SecItemDelete(item as CFDictionary)
        if status != errSecSuccess, status != errSecItemNotFound { NSLog("Mentra: removing the developer token failed: \(status)") }
    }
}

private extension AppleMusicAccess {
    /// The access without the token itself, for the log.
    var logSummary: String {
        switch self {
        case .ready(.musicKit): "ready through MusicKit"
        case .ready(.developerToken): "ready through the saved developer token"
        default: String(describing: self)
        }
    }
}

private extension SongQuery {
    init(_ track: Track) {
        self.init(title: track.title, artist: track.artist, album: track.album, duration: track.duration)
    }
}

private extension AlbumKey {
    init?(_ track: Track) {
        self.init(artist: track.artist, album: track.album)
    }
}
