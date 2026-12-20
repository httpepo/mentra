import CryptoKit
import Foundation
import Network

/// One connection attempt's PKCE pair (RFC 7636): the verifier Mentra keeps until it trades the code for tokens,
/// and the S256 challenge it sends to Spotify first.
struct PKCE {
    let verifier: String

    /// A new verifier: 32 random bytes in base64url, 43 characters, as RFC 7636 recommends.
    init() {
        verifier = SpotifyAuth.randomToken(bytes: 32)
    }

    init(verifier: String) {
        self.verifier = verifier
    }

    /// The SHA-256 of the verifier, in base64url without padding.
    var challenge: String {
        SpotifyAuth.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }
}

/// What Spotify's consent page sent back through the browser.
enum SpotifyRedirect: Equatable {
    /// The user agreed. The code buys the tokens once, together with the attempt's verifier.
    case code(String)
    /// Spotify's error instead, such as access_denied when the user declined.
    case error(String)
}

/// Authorization Code with PKCE for the user's own Spotify app, which needs no client secret. Spotify sends the
/// browser back to a loopback address, where Mentra listens only while a connection attempt runs.
enum SpotifyAuth {
    /// The redirect URI's port. Spotify accepts a loopback redirect URI only with a port, so the port is fixed. It
    /// lies below macOS's ephemeral ports, which start at 49152, and away from the ports development servers use.
    static let port: UInt16 = 43817
    /// What the user adds to their Spotify app. Spotify allows http only on a loopback IP and refuses "localhost".
    static let redirectURI = "http://127.0.0.1:\(port)/callback"
    /// The one scope that reads the queue. It also reads what plays and the account's devices.
    static let scope = "user-read-playback-state"
    /// How long Mentra waits for the browser to come back, in seconds.
    static let timeout: TimeInterval = 300

    static func authorizeURL(clientID: SpotifyClientID, challenge: String, state: String) -> URL {
        URL(string: "https://accounts.spotify.com/authorize?" + SpotifyAPI.formEncoded([
            ("client_id", clientID.raw),
            ("response_type", "code"),
            ("redirect_uri", redirectURI),
            ("state", state),
            ("scope", scope),
            ("code_challenge_method", "S256"),
            ("code_challenge", challenge),
        ]))!
    }

    /// A new value for `state`, which the redirect must bring back unchanged.
    static func randomState() -> String {
        randomToken(bytes: 16)
    }

    /// Listens on 127.0.0.1 at `port` until the browser brings back Spotify's answer for `state`, and shows the
    /// browser a page that says the tab can close. `listening` runs once the port is open, which is the moment to
    /// send the browser to Spotify. A callback with another state, from an earlier attempt or from another page,
    /// gets an error page and leaves the wait running. Throws `SpotifyProblem.portBusy` when another app holds the
    /// port, `SpotifyProblem.timedOut` after `timeout`, and `CancellationError` when the task is cancelled.
    static func receiveRedirect(state: String, port: UInt16 = port, timeout: TimeInterval = timeout,
                                listening: @escaping @Sendable () -> Void) async throws -> SpotifyRedirect {
        let receiver = try RedirectReceiver(port: port, state: state)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                receiver.start(timeout: timeout, listening: listening, continuation: continuation)
            }
        } onCancel: {
            receiver.finish(.failure(CancellationError()))
        }
    }

    /// How the listener answers one request.
    enum Answer: Equatable {
        case accept(SpotifyRedirect)
        /// A callback whose state is not the attempt's.
        case wrongState
        case notFound

        /// The whole HTTP response. Nothing from the request goes into it.
        var response: Data {
            let (status, text) = switch self {
            case .accept(.code): ("200 OK", "Spotify sent Mentra its answer. You can close this tab.")
            case .accept(.error): ("200 OK", "Mentra is not connected to Spotify. You can close this tab.")
            case .wrongState: ("400 Bad Request", "This page belongs to an earlier attempt to connect Mentra. Finish in the newest Spotify tab, or click Connect in Mentra again.")
            case .notFound: ("404 Not Found", "Not found.")
            }
            let body = "<!doctype html><meta charset=\"utf-8\"><title>Mentra</title><p style=\"font: 15px -apple-system, sans-serif; margin: 3em\">\(text)</p>"
            let head = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
            return Data((head + body).utf8)
        }
    }

    /// Reads a request line such as "GET /callback?code=…&state=… HTTP/1.1".
    static func answer(toRequestLine line: String, state: String) -> Answer {
        let parts = line.split(separator: " ")
        guard parts.count == 3, parts[0] == "GET", let target = URLComponents(string: String(parts[1])),
              target.path == "/callback" else { return .notFound }
        let query = Dictionary((target.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        guard query["state"] == state else { return .wrongState }
        if let code = query["code"], !code.isEmpty { return .accept(.code(code)) }
        return .accept(.error(query["error"] ?? "no code"))
    }

    fileprivate static func randomToken(bytes count: Int) -> String {
        var generator = SystemRandomNumberGenerator()
        return base64URL(Data((0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) }))
    }

    fileprivate static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// The one-shot HTTP listener behind `SpotifyAuth.receiveRedirect`. Its state changes only on its serial queue.
private final class RedirectReceiver: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.mentra.spotify.redirect")
    private let listener: NWListener
    private let state: String
    private var continuation: CheckedContinuation<SpotifyRedirect, Error>?
    /// Set once the wait ends, which can happen before `start` when the task is cancelled first.
    private var outcome: Result<SpotifyRedirect, Error>?
    /// Every connection the browser opened, closed when the wait ends.
    private var connections: [NWConnection] = []

    init(port: UInt16, state: String) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port)!)
        listener = try NWListener(using: parameters)
        self.state = state
    }

    func start(timeout: TimeInterval, listening: @escaping @Sendable () -> Void,
               continuation: CheckedContinuation<SpotifyRedirect, Error>) {
        queue.async { [self] in
            if let outcome { return continuation.resume(with: outcome) }
            self.continuation = continuation
            listener.stateUpdateHandler = { [self] state in
                switch state {
                case .ready:
                    listening()
                case .failed(let error), .waiting(let error):
                    end(.failure(error == .posix(.EADDRINUSE) ? SpotifyProblem.portBusy
                                                              : SpotifyProblem.cannotListen(error.localizedDescription)))
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [self] connection in
                connections.append(connection)
                connection.start(queue: queue)
                receiveHead(on: connection, buffer: Data())
            }
            listener.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) { [weak self] in self?.end(.failure(SpotifyProblem.timedOut)) }
        }
    }

    func finish(_ outcome: Result<SpotifyRedirect, Error>) {
        queue.async { [self] in end(outcome) }
    }

    /// Reads up to the blank line that ends the request head. A browser's request head fits in a few kilobytes.
    private func receiveHead(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [self] data, _, isComplete, error in
            let buffer = buffer + (data ?? Data())
            if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                respond(to: buffer[..<end.lowerBound], on: connection)
            } else if isComplete || error != nil || buffer.count > 16_384 {
                connection.cancel()
            } else {
                receiveHead(on: connection, buffer: buffer)
            }
        }
    }

    /// Answers the request, and ends the wait once the browser has the page for the attempt's callback.
    private func respond(to head: Data, on connection: NWConnection) {
        let requestLine = String(decoding: head.prefix { $0 != UInt8(ascii: "\r") }, as: UTF8.self)
        let answer = SpotifyAuth.answer(toRequestLine: requestLine, state: state)
        connection.send(content: answer.response, contentContext: .finalMessage, isComplete: true,
                        completion: .contentProcessed { [self] _ in
            connection.cancel()
            if case .accept(let redirect) = answer { end(.success(redirect)) }
        })
    }

    /// Runs on the queue. The first outcome wins. The listener and its connections close, and the listener drops its
    /// handlers, which hold this object.
    private func end(_ result: Result<SpotifyRedirect, Error>) {
        guard outcome == nil else { return }
        outcome = result
        listener.stateUpdateHandler = nil
        listener.newConnectionHandler = nil
        listener.cancel()
        connections.forEach { $0.cancel() }
        connections = []
        continuation?.resume(with: result)
        continuation = nil
    }
}
