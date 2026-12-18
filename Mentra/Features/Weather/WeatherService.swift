import Foundation
import Observation

extension Prefs {
    static let weatherPageEnabled = PrefKey("weather.pageEnabled", true)
}

/// Placeholder: the Weather feature replaces this file.
@MainActor
@Observable
final class WeatherService {
    func start() {}
}
