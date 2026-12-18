import AppKit

/// Follows Focus through donotdisturbd's log: `log stream` for changes, `log show` for the status at launch.
/// Both run as an ordinary user without a prompt; the Focus database itself needs Full Disk Access.
@MainActor
final class FocusMonitor {
    private let overlays: OverlayCenter
    private var modes = FocusModes()
    /// Nil until the stream or the log history says what it is.
    private var status: FocusStatus?
    /// Counts statuses the stream delivered, so an older answer from the history never replaces a newer one.
    private var streamedStatuses = 0
    private var stream: Process?
    private var streamTask: Task<Void, Never>?
    private var terminationObserver: NSObjectProtocol?

    private static let configurationPath = NSHomeDirectory() + "/Library/DoNotDisturb/DB/ModeConfigurations.json"
    /// How far back to look for the status at launch, shortest first.
    private static let historyWindows = ["10m", "1d", "7d"]

    init(overlays: OverlayCenter) {
        self.overlays = overlays
    }

    func start() {
        guard streamTask == nil else { return }
        if let configuration = FileManager.default.contents(atPath: Self.configurationPath) {
            modes.learn(focusModes(inConfiguration: configuration))
        }
        streamTask = Task { await runStream() }
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
    }

    private func stop() {
        streamTask?.cancel()
        stream?.terminate()
    }

    /// Keeps one `log stream` running, restarting it with backoff whenever it exits.
    private func runStream() async {
        var delay = Duration.seconds(1)
        while !Task.isCancelled {
            let started = ContinuousClock.now
            if let (process, lines) = try? launchLog(["stream", "--process", "donotdisturbd", "--style", "compact"]) {
                stream = process
                Task { await catchUp() }
                for await line in lines { read(line) }
            }
            stream = nil
            if ContinuousClock.now - started > .seconds(60) { delay = .seconds(1) }
            try? await Task.sleep(for: delay)
            delay = min(delay * 2, .seconds(60))
        }
    }

    private func read(_ line: String) {
        modes.learn(focusModes(inLogLine: line))
        guard let new = focusStatus(inLogLine: line) else { return }
        streamedStatuses += 1
        apply(new)
    }

    /// Reads the status the stream has not reported yet: at launch, and after a restart that may have missed a change.
    private func catchUp() async {
        let streamedBefore = streamedStatuses
        for window in Self.historyWindows {
            let history = await focusHistory(window: window)
            guard streamedStatuses == streamedBefore else { return }
            modes.learn(history.modes)
            if let found = history.status { return apply(found) }
        }
        if status == nil { apply(.off) }
    }

    private func apply(_ new: FocusStatus) {
        overlays.isFocusActive = new != .off
        if let event = focusOverlay(previous: status, current: new, modes: modes) {
            overlays.post(.focus(event))
        }
        status = new
    }
}

/// The latest Focus status in donotdisturbd's log over the last `window` (a `log show --last` value such as "10m"),
/// with every mode description seen there, oldest first.
private func focusHistory(window: String) async -> (status: FocusStatus?, modes: [FocusMode]) {
    var status: FocusStatus?
    var modes: [FocusMode] = []
    guard let (process, lines) = try? launchLog(["show", "--last", window, "--process", "donotdisturbd", "--style", "compact"])
    else { return (nil, []) }
    defer { if process.isRunning { process.terminate() } }
    for await line in lines {
        if let found = focusStatus(inLogLine: line) { status = found }
        modes += focusModes(inLogLine: line)
    }
    return (status, modes)
}

/// Starts /usr/bin/log with `arguments` and returns it with its output, line by line, until it exits.
private func launchLog(_ arguments: [String]) throws -> (Process, AsyncMapSequence<AsyncStream<Data>, String>) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = ["-c", logWatchdog, "mentra-log"] + arguments
    let output = Pipe()
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    try process.run()
    return (process, output.fileHandleForReading.lines().map { String(decoding: $0, as: UTF8.self) })
}

/// Runs `/usr/bin/log` with the script's arguments and ends it within two seconds of Mentra exiting, however
/// Mentra exits. Quitting terminates this wrapper, and its trap stops `log` at once. A force quit or a crash
/// skips that, and a quiet `log stream` would only notice at its next write, which can be days away, so a
/// watcher polls Mentra's pid and stops `log` when Mentra is gone.
private let logWatchdog = """
/usr/bin/log "$@" &
child=$!
( while kill -0 $PPID 2>/dev/null; do sleep 2; done; kill $child 2>/dev/null ) </dev/null >/dev/null 2>&1 &
watcher=$!
trap 'kill $child $watcher 2>/dev/null; exit 143' TERM INT HUP
wait $child
status=$?
kill $watcher 2>/dev/null
exit $status
"""
