import AppKit
import Observation
import os

enum UpdateState: Equatable {
    case checking
    case checkFailed
    case upToDate
    case available(MentraRelease)
    case downloading(MentraRelease, fraction: Double)
    case verifying(MentraRelease)
    case ready(StagedUpdate)
    case installing(MentraRelease)
    case failed(MentraRelease, UpdateError)

    var release: MentraRelease? {
        switch self {
        case .checking, .checkFailed, .upToDate: nil
        case .available(let release), .downloading(let release, _), .verifying(let release), .installing(let release),
             .failed(let release, _): release
        case .ready(let staged): staged.release
        }
    }

    var isUpdating: Bool {
        switch self {
        case .downloading, .verifying, .ready, .installing: true
        case .checking, .checkFailed, .upToDate, .available, .failed: false
        }
    }
}

@MainActor
@Observable
final class UpdateService {
    private(set) var state: UpdateState = .checking

    @ObservationIgnored private var checkTask: Task<Void, Never>?
    @ObservationIgnored private var downloadTask: Task<Void, Never>?
    @ObservationIgnored private var terminationObserver: NSObjectProtocol?
    @ObservationIgnored private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.waitsForConnectivity = true
        configuration.timeoutIntervalForResource = 15
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
    }

    func start() {
        guard terminationObserver == nil else { return }
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                if case .ready(let staged) = self?.state { staged.discard() }
            }
        }
        Task {
            while !Task.isCancelled {
                check()
                try? await Task.sleep(for: .seconds(6 * 60 * 60))
            }
        }
    }

    func check() {
        guard checkTask == nil, !state.isUpdating else { return }
        if state.release == nil { state = .checking }
        checkTask = Task {
            defer { checkTask = nil }
            do {
                let (data, response) = try await session.data(for: ReleaseAPI.latest())
                let latest = try ReleaseAPI.parseLatest(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
                guard !state.isUpdating, state.release != latest else { return }
                if let running = AppVersion.running, latest.version > running {
                    state = .available(latest)
                } else {
                    state = .upToDate
                }
            } catch {
                updateLog.error("Checking for updates failed: \(error.localizedDescription, privacy: .public)")
                if state.release == nil { state = .checkFailed }
            }
        }
    }

    func download() {
        guard let release = state.release, !state.isUpdating else { return }
        state = .downloading(release, fraction: 0)
        downloadTask = Task {
            do throws(UpdateError) {
                let trust = try UpdateTrust.ofRunningApp()
                let downloaded = try await release.download { fraction in
                    if !Task.isCancelled { state = .downloading(release, fraction: fraction) }
                }
                guard !Task.isCancelled else { return downloaded.discard() }
                state = .verifying(release)
                state = .ready(try await downloaded.stage(replacing: Bundle.main.bundleURL, trust: trust))
            } catch {
                if !Task.isCancelled { fail(release, error) }
            }
        }
    }

    func cancelDownload() {
        guard case .downloading(let release, _) = state else { return }
        downloadTask?.cancel()
        state = .available(release)
    }

    func restart() {
        guard case .ready(let staged) = state else { return }
        state = .installing(staged.release)
        Task {
            do throws(UpdateError) {
                try await staged.install()
                NSApp.terminate(nil)
            } catch {
                fail(staged.release, error)
            }
        }
    }

    private func fail(_ release: MentraRelease, _ error: UpdateError) {
        updateLog.error("Updating to \(release.version, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        state = .failed(release, error)
    }
}

private let updateLog = Logger(subsystem: "app.mentra.Mentra", category: "update")
