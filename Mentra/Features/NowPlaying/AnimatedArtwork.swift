import Foundation
import MusicKit
import Observation
import os
import Security

enum AppleMusicRoute: Equatable {
    case musicKit
    case developerToken(DeveloperToken)
}

enum AppleMusicAccess: Equatable {
    case checking
    case ready(AppleMusicRoute)
    case notSetUp(musicKitError: String)
    case tokenExpired(Date)
    case tokenRejected
    case unreachable
}

enum AppleMusicPermission: Equatable {
    case notAsked
    case allowed
    case denied
    case restricted
}

extension AppleMusicPermission {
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

enum MotionArt: Equatable {
    case unavailable(Reason)
    case searching
    case none
    case ready(URL)

    enum Reason: Equatable {
        case turnedOff
        case noAccess
        case lookupFailed
    }
}

@MainActor
@Observable
final class AnimatedArtwork {
    private(set) var access: AppleMusicAccess = .checking
    private(set) var permission = AppleMusicPermission(MusicAuthorization.currentStatus)
    private(set) var savedToken: DeveloperToken?
    private var isEnabled = Prefs.get(Prefs.animatedArtwork)
    private var cache = MotionArtCache(file: AnimatedArtwork.cacheFile)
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

    func follow(_ track: Track?, enabled: Bool) {
        if enabled != isEnabled { isEnabled = enabled }
        followed = track
        if let album = track.flatMap({ AlbumKey($0) }), attempts[album] == .failed { attempts[album] = nil }
        Task { await lookUpFollowed() }
    }

    func checkAccessIfNeeded() {
        if AppleMusicPermission(MusicAuthorization.currentStatus) != permission { accessCheck = nil }
        if case .notSetUp = access { accessCheck = nil }
        guard accessCheck == nil else { return }
        Task {
            _ = await currentAccess()
            await lookUpFollowed()
        }
    }

    func askForAppleMusic() {
        Task {
            permission = AppleMusicPermission(await MusicAuthorization.request())
            restart()
        }
    }

    func saveToken(_ token: DeveloperToken) {
        Task {
            await Task.detached { tokenKeychain.save(token.raw) }.value
            restart()
        }
    }

    func removeToken() {
        Task {
            await Task.detached { tokenKeychain.delete() }.value
            restart()
        }
    }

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
                accessCheck = nil
                Task { _ = await currentAccess() }
            }
        }
    }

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

    nonisolated private static func findAccess(session: URLSession, permission: AppleMusicPermission) async -> AccessCheck {
        let token = tokenKeychain.read().flatMap(DeveloperToken.init)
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

private let tokenKeychain = KeychainItem(service: "apple-music", account: "developer-token",
                                         label: "Mentra Apple Music developer token")

private extension AppleMusicAccess {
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
