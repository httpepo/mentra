import CryptoKit
import Foundation

/// The API key and shared secret of the user's own Last.fm API account, which every call is signed with.
struct LastFMApp: Equatable {
    let key: String
    let secret: String

    /// Reads a pasted key and secret, without the spaces and line breaks around them. Nil unless both are usable.
    init?(key: String, secret: String) {
        guard let key = Self.key(key), let secret = Self.secret(secret) else { return nil }
        self.key = key
        self.secret = secret
    }

    /// The pasted text as an API key: 32 letters and digits, as Last.fm documents its keys.
    static func key(_ text: String) -> String? {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return key.count == 32 && key.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } ? key : nil
    }

    /// The pasted text as a shared secret. Last.fm documents no format for it, so any text without spaces passes,
    /// and a wrong secret shows as Last.fm's own error when connecting.
    static func secret(_ text: String) -> String? {
        let secret = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !secret.isEmpty && !secret.contains(where: \.isWhitespace) ? secret : nil
    }
}

/// A user's Last.fm session: the key that signs calls on their behalf, and their user name.
struct LastFMSession: Equatable, Decodable {
    var name: String
    var key: String
}

/// The Last.fm account Mentra is connected to: the API account that signs calls, and the user's session.
struct LastFMAccount: Equatable {
    var app: LastFMApp
    var session: LastFMSession
}

/// A play to scrobble: the song and when it started playing.
struct Scrobble: Equatable {
    var track: ScrobbleTrack
    var startedAt: Date
}

/// Why a Last.fm call failed, sorted by what the caller does next.
enum LastFMFailure: Error, Equatable {
    /// No answer, or Last.fm is offline or busy for now. The same call can work later.
    case temporary(String)
    /// Last.fm no longer accepts the session key, as when the user took Mentra's access away.
    case invalidSession
    /// Last.fm turned the call down, and would turn the same call down again.
    case rejected(code: Int, message: String)

    /// Sorts an error code as Last.fm's scrobbling documentation does: 11 and 16 are worth retrying, 9 needs a new
    /// session, and every other code means the call itself is wrong. Rate limiting (29) is temporary too, since
    /// it passes.
    init(code: Int, message: String) {
        switch code {
        case 9: self = .invalidSession
        case 11, 16, 29: self = .temporary(message)
        default: self = .rejected(code: code, message: message)
        }
    }

    /// The reason Music settings shows.
    var message: String {
        switch self {
        case .temporary(let message), .rejected(_, let message): message
        case .invalidSession: "Last.fm no longer accepts Mentra's session. Connect again to keep scrobbling."
        }
    }
}

/// What auth.getSession says while the user decides whether to approve Mentra.
enum SessionPoll: Equatable {
    case approved(LastFMSession)
    /// The user has not approved the token yet.
    case waiting
}

/// What Last.fm did with a batch of scrobbles. An ignored scrobble failed Last.fm's filters, as a timestamp too
/// far in the past does. That is no error, and sending it again would only be ignored again.
struct ScrobbleReceipt: Equatable {
    var accepted: Int
    var ignored: Int
}

/// The Last.fm API calls Mentra makes, and the parsers that turn their answers into the types above. Every check
/// on an answer happens here, so code past these functions trusts what it gets.
enum LastFMAPI {
    /// Where the user makes the API account whose key and shared secret Mentra signs with.
    static let accountPage = URL(string: "https://www.last.fm/api/account/create")!
    /// The most scrobbles one track.scrobble call carries.
    static let batchLimit = 50

    private static let endpoint = URL(string: "https://ws.audioscrobbler.com/2.0/")!

    static func getToken(_ app: LastFMApp) -> URLRequest {
        post(["method": "auth.getToken", "api_key": app.key], secret: app.secret)
    }

    /// The page where the user approves Mentra for `token`.
    static func approvalPage(token: String, app: LastFMApp) -> URL {
        var page = URLComponents(string: "https://www.last.fm/api/auth/")!
        page.queryItems = [URLQueryItem(name: "api_key", value: app.key), URLQueryItem(name: "token", value: token)]
        return page.url!
    }

    static func getSession(token: String, app: LastFMApp) -> URLRequest {
        post(["method": "auth.getSession", "api_key": app.key, "token": token], secret: app.secret)
    }

    static func updateNowPlaying(_ track: ScrobbleTrack, account: LastFMAccount) -> URLRequest {
        var parameters = ["method": "track.updateNowPlaying"]
        add(track, to: &parameters, index: nil)
        return post(parameters, account: account)
    }

    /// One call for the first `batchLimit` scrobbles, in Last.fm's array notation.
    static func scrobble(_ scrobbles: [Scrobble], account: LastFMAccount) -> URLRequest {
        var parameters = ["method": "track.scrobble"]
        for (index, scrobble) in scrobbles.prefix(batchLimit).enumerated() {
            add(scrobble.track, to: &parameters, index: index)
            parameters["timestamp[\(index)]"] = String(Int(scrobble.startedAt.timeIntervalSince1970))
        }
        return post(parameters, account: account)
    }

    /// A call's api_sig: the MD5, in hex, of every parameter but `format` and `callback`, as name then value,
    /// sorted by name in ASCII order ("artist[10]" comes before "artist[1]"), followed by the shared secret, all
    /// in UTF-8.
    static func signature(of parameters: [String: String], secret: String) -> String {
        let signed = parameters
            .filter { $0.key != "format" && $0.key != "callback" }
            .sorted { $0.key.utf8.lexicographicallyPrecedes($1.key.utf8) }
            .map { $0.key + $0.value }
            .joined() + secret
        return Insecure.MD5.hash(data: Data(signed.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Adds a song's fields, numbered with `index` when given. The album and the length go only when known.
    private static func add(_ track: ScrobbleTrack, to parameters: inout [String: String], index: Int?) {
        let suffix = index.map { "[\($0)]" } ?? ""
        parameters["artist" + suffix] = track.artist
        parameters["track" + suffix] = track.title
        if !track.album.isEmpty { parameters["album" + suffix] = track.album }
        if let duration = track.duration { parameters["duration" + suffix] = String(Int(duration.rounded())) }
    }

    /// A call made in the user's session.
    private static func post(_ parameters: [String: String], account: LastFMAccount) -> URLRequest {
        var parameters = parameters
        parameters["api_key"] = account.app.key
        parameters["sk"] = account.session.key
        return post(parameters, secret: account.app.secret)
    }

    /// A signed POST that asks for JSON, with the parameters form-encoded in UTF-8, as Last.fm takes every write.
    private static func post(_ parameters: [String: String], secret: String) -> URLRequest {
        var parameters = parameters
        parameters["api_sig"] = signature(of: parameters, secret: secret)
        parameters["format"] = "json"
        var request = URLRequest(url: endpoint, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        request.setValue("Mentra/\(version) (macOS)", forHTTPHeaderField: "User-Agent")
        request.httpBody = Data(parameters.sorted { $0.key < $1.key }
            .map { "\(formEncoded($0.key))=\(formEncoded($0.value))" }
            .joined(separator: "&").utf8)
        return request
    }

    /// Percent-encodes all but unreserved characters, so "&", "=", "+" and spaces in a title arrive intact.
    private static func formEncoded(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }

    private static let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")

    // MARK: Answers

    static func parseToken(_ data: Data) throws -> String {
        let token = try decode(TokenAnswer.self, from: data).token
        guard !token.isEmpty else { throw LastFMFailure.temporary(unreadable) }
        return token
    }

    static func parseSession(_ data: Data) throws -> SessionPoll {
        do {
            let session = try decode(SessionAnswer.self, from: data).session
            guard !session.name.isEmpty, !session.key.isEmpty else { throw LastFMFailure.temporary(unreadable) }
            return .approved(session)
        } catch LastFMFailure.rejected(code: 14, _) {
            return .waiting
        }
    }

    static func parseNowPlaying(_ data: Data) throws {
        _ = try decode(NowPlayingAnswer.self, from: data)
    }

    static func parseScrobbles(_ data: Data) throws -> ScrobbleReceipt {
        let counts = try decode(ScrobblesAnswer.self, from: data).scrobbles.counts
        return ScrobbleReceipt(accepted: counts?.accepted.value ?? 0, ignored: counts?.ignored.value ?? 0)
    }

    /// Decodes Last.fm's answer: its error when it is one, whatever the HTTP status, or else `Answer`. An answer
    /// that is neither, such as a proxy's error page, counts as no answer.
    private static func decode<Answer: Decodable>(_ type: Answer.Type, from data: Data) throws -> Answer {
        let decoder = JSONDecoder()
        if let error = try? decoder.decode(ErrorAnswer.self, from: data) {
            throw LastFMFailure(code: error.error.value, message: error.message ?? "Last.fm error \(error.error.value)")
        }
        guard let answer = try? decoder.decode(Answer.self, from: data) else { throw LastFMFailure.temporary(unreadable) }
        return answer
    }

    private static let unreadable = "Last.fm sent an answer Mentra could not read."

    private struct ErrorAnswer: Decodable {
        var error: LooseInt
        var message: String?
    }

    private struct TokenAnswer: Decodable {
        var token: String
    }

    private struct SessionAnswer: Decodable {
        var session: LastFMSession
    }

    private struct NowPlayingAnswer: Decodable {
        var nowplaying: Content
        struct Content: Decodable {}
    }

    private struct ScrobblesAnswer: Decodable {
        var scrobbles: Scrobbles

        struct Scrobbles: Decodable {
            var counts: Counts?

            private enum CodingKeys: String, CodingKey {
                case counts = "@attr"
            }
        }

        struct Counts: Decodable {
            var accepted: LooseInt
            var ignored: LooseInt
        }
    }

    /// A number that Last.fm writes as a number in some answers and as text in others.
    private struct LooseInt: Decodable {
        var value: Int

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let number = try? container.decode(Int.self) {
                value = number
            } else if let number = Int(try container.decode(String.self)) {
                value = number
            } else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a number")
            }
        }
    }
}
