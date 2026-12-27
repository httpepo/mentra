import CryptoKit
import Foundation

struct LastFMApp: Equatable {
    let key: String
    let secret: String

    init?(key: String, secret: String) {
        guard let key = Self.key(key), let secret = Self.secret(secret) else { return nil }
        self.key = key
        self.secret = secret
    }

    static func key(_ text: String) -> String? {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return key.count == 32 && key.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } ? key : nil
    }

    static func secret(_ text: String) -> String? {
        let secret = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !secret.isEmpty && !secret.contains(where: \.isWhitespace) ? secret : nil
    }
}

struct LastFMSession: Equatable, Decodable {
    var name: String
    var key: String
}

struct LastFMAccount: Equatable {
    var app: LastFMApp
    var session: LastFMSession
}

struct Scrobble: Equatable {
    var track: ScrobbleTrack
    var startedAt: Date
}

enum LastFMFailure: Error, Equatable {
    case temporary(String)
    case invalidSession
    case rejected(code: Int, message: String)

    init(code: Int, message: String) {
        switch code {
        case 9: self = .invalidSession
        case 11, 16, 29: self = .temporary(message)
        default: self = .rejected(code: code, message: message)
        }
    }

    var message: String {
        switch self {
        case .temporary(let message), .rejected(_, let message): message
        case .invalidSession: "Last.fm no longer accepts Mentra's session. Connect again to keep scrobbling."
        }
    }
}

enum SessionPoll: Equatable {
    case approved(LastFMSession)
    case waiting
}

struct ScrobbleReceipt: Equatable {
    var accepted: Int
    var ignored: Int
}

enum LastFMAPI {
    static let accountPage = URL(string: "https://www.last.fm/api/account/create")!
    static let batchLimit = 50

    private static let endpoint = URL(string: "https://ws.audioscrobbler.com/2.0/")!

    static func getToken(_ app: LastFMApp) -> URLRequest {
        post(["method": "auth.getToken", "api_key": app.key], secret: app.secret)
    }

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

    static func scrobble(_ scrobbles: [Scrobble], account: LastFMAccount) -> URLRequest {
        var parameters = ["method": "track.scrobble"]
        for (index, scrobble) in scrobbles.prefix(batchLimit).enumerated() {
            add(scrobble.track, to: &parameters, index: index)
            parameters["timestamp[\(index)]"] = String(Int(scrobble.startedAt.timeIntervalSince1970))
        }
        return post(parameters, account: account)
    }

    static func signature(of parameters: [String: String], secret: String) -> String {
        let signed = parameters
            .filter { $0.key != "format" && $0.key != "callback" }
            .sorted { $0.key.utf8.lexicographicallyPrecedes($1.key.utf8) }
            .map { $0.key + $0.value }
            .joined() + secret
        return Insecure.MD5.hash(data: Data(signed.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func add(_ track: ScrobbleTrack, to parameters: inout [String: String], index: Int?) {
        let suffix = index.map { "[\($0)]" } ?? ""
        parameters["artist" + suffix] = track.artist
        parameters["track" + suffix] = track.title
        if !track.album.isEmpty { parameters["album" + suffix] = track.album }
        if let duration = track.duration { parameters["duration" + suffix] = String(Int(duration.rounded())) }
    }

    private static func post(_ parameters: [String: String], account: LastFMAccount) -> URLRequest {
        var parameters = parameters
        parameters["api_key"] = account.app.key
        parameters["sk"] = account.session.key
        return post(parameters, secret: account.app.secret)
    }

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

    private static func formEncoded(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }

    private static let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")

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
