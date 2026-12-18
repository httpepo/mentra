import Observation
import SwiftUI

/// Placeholder: the Equalizer feature replaces this file.
@MainActor
@Observable
final class EqualizerService {
    func start() {}
}

struct EqualizerSettingsPane: View {
    let service: EqualizerService

    var body: some View {
        Form { Text("Equalizer settings will live here.") }.formStyle(.grouped)
    }
}
