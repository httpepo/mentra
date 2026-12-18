import Observation
import SwiftUI

/// Placeholder: the Lock Screen feature replaces this file.
@MainActor
@Observable
final class LockScreenService {
    private let lock: LockStateMonitor
    private let nowPlaying: NowPlayingService

    init(lock: LockStateMonitor, nowPlaying: NowPlayingService) {
        self.lock = lock
        self.nowPlaying = nowPlaying
    }

    func start() {}
}

struct LockScreenSettingsPane: View {
    let service: LockScreenService

    var body: some View {
        Form { Text("Lock screen settings will live here.") }.formStyle(.grouped)
    }
}
