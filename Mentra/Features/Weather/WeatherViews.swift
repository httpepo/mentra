import SwiftUI

/// Placeholder: the Weather feature replaces this file.
struct WeatherPage: View {
    let service: WeatherService

    var body: some View {
        Text("Weather").foregroundStyle(.white.opacity(0.6))
    }
}

struct WeatherSettingsPane: View {
    let service: WeatherService

    var body: some View {
        Form { Text("Weather settings will live here.") }.formStyle(.grouped)
    }
}
