import Observation
import SwiftUI

/// Placeholder: the Face Unlock feature replaces this file.
@MainActor
@Observable
final class FaceUnlockService {
    private let lock: LockStateMonitor

    init(lock: LockStateMonitor) {
        self.lock = lock
    }

    func start() {}
}

struct FaceUnlockSettingsPane: View {
    let service: FaceUnlockService

    var body: some View {
        Form { Text("Face Unlock settings will live here.") }.formStyle(.grouped)
    }
}
