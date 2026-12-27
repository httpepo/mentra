import Foundation

enum NowPlayingBridge {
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

    static let healthyRun: TimeInterval = 60

    static func restartDelay(afterFailures failures: Int) -> TimeInterval? {
        failures < 15 ? min(Double(failures) * 1.5, 10) : nil
    }

    private struct MissingFiles: Error {}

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

        await withTaskCancellationHandler {
            var artworks: [Artwork] = []
            for await line in output.fileHandleForReading.lines() {
                do {
                    let report = try Report(bridgeLine: line, now: Date(),
                                            uptime: ProcessInfo.processInfo.systemUptime, previousArtworks: artworks)
                    let decoded = report.artworks
                    if !decoded.isEmpty { artworks = decoded }
                    yield(report)
                } catch {
                    NSLog("Mentra: unreadable Now Playing line: \(error)")
                }
            }
        } onCancel: {
            process.terminate()
        }
    }
}
