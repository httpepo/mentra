import Foundation

/// Runs MentraBridge inside /usr/bin/perl and parses its stdout into reports. mediaremoted serves the Now Playing
/// state to perl but not to Mentra, so reading it takes this separate process (see mentra-nowplaying.pl).
enum NowPlayingBridge {
    /// Reports until the consuming task is cancelled. When perl dies it starts again after a growing delay,
    /// and the stream finishes after 15 failures in a row. A run that lasted a minute clears the count.
    static func reports() -> AsyncStream<Report> {
        AsyncStream { continuation in
            let task = Task.detached {
                var failures = 0
                while !Task.isCancelled {
                    let started = Date()
                    do {
                        try await run { continuation.yield($0) }
                    } catch {
                        NSLog("Mentra: Now Playing bridge stopped: \(error)")
                    }
                    if Date().timeIntervalSince(started) >= healthyRun { failures = 0 }
                    failures += 1
                    guard let delay = restartDelay(afterFailures: failures) else {
                        NSLog("Mentra: Now Playing bridge gave up after \(failures) failures")
                        break
                    }
                    try? await Task.sleep(for: .seconds(delay))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// A run at least this long counts as healthy and clears the failure count.
    static let healthyRun: TimeInterval = 60

    /// Seconds to wait before starting perl again after `failures` failures in a row, or nil to give up.
    static func restartDelay(afterFailures failures: Int) -> TimeInterval? {
        failures < 15 ? min(Double(failures) * 1.5, 10) : nil
    }

    private struct MissingFiles: Error {}

    /// Starts perl and yields a report per line until perl exits or the task is cancelled.
    private static func run(_ yield: (Report) -> Void) async throws {
        guard let script = Bundle.main.url(forResource: "mentra-nowplaying", withExtension: "pl"),
              let frameworks = Bundle.main.privateFrameworksURL else { throw MissingFiles() }
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/perl")
        process.arguments = [script.path, frameworks.appending(path: "MentraBridge.framework/MentraBridge").path]
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        defer { if process.isRunning { process.terminate() } }

        try await withTaskCancellationHandler {
            var artwork: Artwork?
            var line: [UInt8] = []
            for try await byte in output.fileHandleForReading.bytes {
                guard byte == UInt8(ascii: "\n") else {
                    line.append(byte)
                    continue
                }
                do {
                    let report = try Report(bridgeLine: Data(line), now: Date(),
                                            uptime: ProcessInfo.processInfo.systemUptime, previousArtwork: artwork)
                    artwork = report.track?.artwork ?? artwork
                    yield(report)
                } catch {
                    NSLog("Mentra: unreadable Now Playing line: \(error)")
                }
                line.removeAll(keepingCapacity: true)
            }
        } onCancel: {
            process.terminate()
        }
    }
}
