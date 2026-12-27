import AppKit

@MainActor
final class FocusMonitor {
    private let overlays: OverlayCenter
    private var modes = FocusModes()
    private var status: FocusStatus?
    private var streamedStatuses = 0
    private var stream: Process?
    private var streamTask: Task<Void, Never>?
    private var terminationObserver: NSObjectProtocol?

    private static let configurationPath = NSHomeDirectory() + "/Library/DoNotDisturb/DB/ModeConfigurations.json"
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
