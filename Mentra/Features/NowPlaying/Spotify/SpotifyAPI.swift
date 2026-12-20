import Foundation

/// The Client ID of the user's own Spotify app, as pasted in Music settings. Spotify documents no format, so this
/// only turns away text with anything but letters and digits, such as a pasted URL. Spotify decides whether the ID
/// works.
struct SpotifyClientID: Equatable {
    let raw: String

    init?(_ text: String) {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, raw.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        self.raw = raw
    }
}

/// The tokens of a connected account, kept in the login keychain as JSON.
struct SpotifyTokens: Codable, Equatable {
    /// The app the tokens belong to. A refresh must name the same app.
    var clientID: String
    var accessToken: String
    var refreshToken: String
    var expires: Date
}

/// Why connecting to Spotify or reading its queue failed. Music settings explains each case.
enum SpotifyProblem: Error, Equatable {
    /// Another app listens on the redirect URI's port.
    case portBusy
    /// The listener could not open for another reason.
    case cannotListen(String)
    /// The browser did not come back within `SpotifyAuth.timeout`.
    case timedOut
    /// Spotify's consent page answered with this error, such as access_denied.
    case authorization(String)
    /// The token endpoint answered invalid_client: Spotify knows no app with this Client ID.
    case unknownClient
    /// The token endpoint answered invalid_grant: the code or the refresh token no longer works, for example
    /// because the user removed the app's access. Only connecting again helps.
    case grantRejected
    /// Spotify refused the request with this status and, when it gave one, this message.
    case refused(status: Int, message: String?)
    /// 429: Spotify asks Mentra to wait this many seconds before the next request.
    case rateLimited(retryAfter: TimeInterval)
    /// No answer, or a server error.
    case unavailable
    /// An answer that does not have the shape the API documents.
    case unreadable
}

/// Spotify's queue as the Web API reports it.
struct SpotifyQueue: Equatable {
    /// The name of the song or episode that plays now, which the queue follows. Nil when nothing plays.
    var playing: String?
    var entries: [SpotifyQueueEntry]
}

/// One song or episode in Spotify's queue, and where its cover is.
struct SpotifyQueueEntry: Equatable {
    var item: QueueItem
    /// The smallest cover Spotify lists. Nil when it lists none.
    var image: URL?
}

/// The Spotify requests Mentra makes and the parsers that turn the answers into the types above. Every check on an
/// answer happens here, so code past these functions trusts what it gets.
enum SpotifyAPI {
    static let tokenURL = URL(string: "https://accounts.spotify.com/api/token")!
    static let queueURL = URL(string: "https://api.spotify.com/v1/me/player/queue")!

    /// Trades the redirect's code for tokens. The verifier proves that this app started the attempt.
    static func tokens(exchanging code: String, verifier: String, clientID: SpotifyClientID,
                       session: URLSession) async throws -> SpotifyTokens {
        let (data, status, retryAfter) = try await send(tokenRequest([
            ("grant_type", "authorization_code"),
            ("code", code),
            ("redirect_uri", SpotifyAuth.redirectURI),
            ("client_id", clientID.raw),
            ("code_verifier", verifier),
        ]), session: session)
        return try parseTokens(data, status: status, retryAfter: retryAfter, clientID: clientID.raw,
                               previousRefreshToken: nil, now: .now)
    }

    /// New tokens for `tokens`. When Spotify sends a new refresh token, the old one stops working.
    static func tokens(refreshing tokens: SpotifyTokens, session: URLSession) async throws -> SpotifyTokens {
        let (data, status, retryAfter) = try await send(tokenRequest([
            ("grant_type", "refresh_token"),
            ("refresh_token", tokens.refreshToken),
            ("client_id", tokens.clientID),
        ]), session: session)
        return try parseTokens(data, status: status, retryAfter: retryAfter, clientID: tokens.clientID,
                               previousRefreshToken: tokens.refreshToken, now: .now)
    }

    static func queue(accessToken: String, session: URLSession) async throws -> SpotifyQueue {
        var request = URLRequest(url: queueURL)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, status, retryAfter) = try await send(request, session: session)
        return try parseQueue(data, status: status, retryAfter: retryAfter)
    }

    /// `name=value` pairs joined by "&", with every character outside RFC 3986's unreserved set percent-encoded.
    static func formEncoded(_ fields: [(String, String)]) -> String {
        fields.map { "\($0)=\($1.addingPercentEncoding(withAllowedCharacters: unreserved)!)" }.joined(separator: "&")
    }

    /// The tokens of a token endpoint answer. Spotify leaves out the refresh token when the old one stays valid.
    static func parseTokens(_ data: Data, status: Int, retryAfter: String?, clientID: String,
                            previousRefreshToken: String?, now: Date) throws -> SpotifyTokens {
        guard status == 200 else { throw problem(status: status, data: data, retryAfter: retryAfter) }
        guard let answer = try? decoder.decode(TokenAnswer.self, from: data),
              let refreshToken = answer.refreshToken ?? previousRefreshToken else { throw SpotifyProblem.unreadable }
        return SpotifyTokens(clientID: clientID, accessToken: answer.accessToken, refreshToken: refreshToken,
                             expires: now.addingTimeInterval(answer.expiresIn))
    }

    /// The songs and episodes of a queue answer, in play order. A song can be queued twice, so each item's ID is
    /// its position and its URI. No item is dropped: a queued song plays by skipping to its position.
    static func parseQueue(_ data: Data, status: Int, retryAfter: String?) throws -> SpotifyQueue {
        if status == 204 || (status == 200 && data.isEmpty) { return SpotifyQueue(playing: nil, entries: []) }
        guard status == 200 else { throw problem(status: status, data: data, retryAfter: retryAfter) }
        guard let answer = try? decoder.decode(QueueAnswer.self, from: data) else { throw SpotifyProblem.unreadable }
        return SpotifyQueue(playing: answer.currentlyPlaying?.name, entries: answer.queue.enumerated().map { index, item in
            SpotifyQueueEntry(item: QueueItem(id: QueueItemID(raw: "\(index):\(item.uri ?? "")"),
                                              title: item.name ?? "",
                                              artist: item.artist,
                                              album: item.album?.name ?? "",
                                              duration: item.durationMs.flatMap { $0 > 0 ? $0 / 1000 : nil },
                                              artwork: nil),
                              image: item.smallestImage)
        })
    }

    /// The problem behind a failed answer. Spotify uses two error shapes: the token endpoint's
    /// `{"error": "invalid_grant", "error_description": …}` and the Web API's `{"error": {"status": 401, "message": …}}`.
    static func problem(status: Int, data: Data, retryAfter: String?) -> SpotifyProblem {
        let oauth = try? decoder.decode(OAuthError.self, from: data)
        switch oauth?.error {
        case "invalid_grant": return .grantRejected
        case "invalid_client": return .unknownClient
        default: break
        }
        switch status {
        case 429: return .rateLimited(retryAfter: retryAfter.flatMap { TimeInterval($0) } ?? 1)
        case 500...: return .unavailable
        default:
            let api = try? decoder.decode(APIError.self, from: data)
            return .refused(status: status, message: api?.error.message ?? oauth?.errorDescription ?? oauth?.error)
        }
    }

    private static func tokenRequest(_ fields: [(String, String)]) -> URLRequest {
        var request = URLRequest(url: tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(formEncoded(fields).utf8)
        return request
    }

    /// The body, the status and the Retry-After header of the answer.
    private static func send(_ request: URLRequest, session: URLSession) async throws -> (Data, Int, String?) {
        let (data, response) = try await session.data(for: request)
        let http = response as? HTTPURLResponse
        return (data, http?.statusCode ?? 0, http?.value(forHTTPHeaderField: "Retry-After"))
    }

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    private static let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")

    private struct TokenAnswer: Decodable {
        var accessToken: String
        var expiresIn: TimeInterval
        var refreshToken: String?
    }

    private struct OAuthError: Decodable {
        var error: String
        var errorDescription: String?
    }

    private struct APIError: Decodable {
        struct Detail: Decodable {
            var message: String?
        }
        var error: Detail
    }

    private struct QueueAnswer: Decodable {
        var currentlyPlaying: Item?
        var queue: [Item]
    }

    /// A TrackObject or an EpisodeObject. Every field may be missing, as for a local file.
    private struct Item: Decodable {
        var type: String?
        var uri: String?
        var name: String?
        var durationMs: Double?
        var artists: [Named]?
        var album: Album?
        var show: Show?
        var images: [Image]?

        /// The artists of a song, or the show of an episode.
        var artist: String {
            type == "episode" ? show?.name ?? "" : (artists ?? []).compactMap(\.name).joined(separator: ", ")
        }

        var smallestImage: URL? {
            (album?.images ?? images ?? show?.images ?? [])
                .compactMap { image in image.secureURL.map { (url: $0, width: image.width ?? .max) } }
                .min { $0.width < $1.width }?.url
        }
    }

    private struct Named: Decodable {
        var name: String?
    }

    private struct Album: Decodable {
        var name: String?
        var images: [Image]?
    }

    private struct Show: Decodable {
        var name: String?
        var images: [Image]?
    }

    private struct Image: Decodable {
        var url: String?
        var width: Int?

        var secureURL: URL? {
            url.flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
        }
    }
}
