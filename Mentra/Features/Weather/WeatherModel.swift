import Foundation

struct Coordinate: Codable, Hashable {
    var latitude: Double
    var longitude: Double
}

/// A named place a forecast is for.
struct Place: Codable, Hashable {
    var name: String
    var region: String?
    var country: String?
    var coordinate: Coordinate

    /// What tells two places with the same name apart, such as "Ohio, United States".
    var detail: String {
        [region, country].compactMap { $0 }.filter { !$0.isEmpty && $0 != name }.joined(separator: ", ")
    }
}

/// A temperature in degrees Celsius, the unit Mentra asks Open-Meteo for.
struct Temperature: Codable, Hashable, Comparable {
    var celsius: Double

    static func < (lhs: Temperature, rhs: Temperature) -> Bool { lhs.celsius < rhs.celsius }

    func degrees(in unit: TemperatureUnit) -> Int {
        switch unit {
        case .celsius: Int(celsius.rounded())
        case .fahrenheit: Int((celsius * 9 / 5 + 32).rounded())
        }
    }

    /// "21°". The unit is chosen once in settings rather than repeated on every number.
    func text(in unit: TemperatureUnit) -> String { "\(degrees(in: unit))°" }
}

/// A wind speed in kilometres per hour, the unit Mentra asks Open-Meteo for.
struct WindSpeed: Codable, Hashable {
    var kilometersPerHour: Double

    var measurement: Measurement<UnitSpeed> { Measurement(value: kilometersPerHour, unit: .kilometersPerHour) }
}

enum TemperatureUnit: Equatable {
    case celsius, fahrenheit
}

/// The Units setting. Automatic follows the temperature unit set for the Mac's region.
enum UnitsPreference: String, CaseIterable, Identifiable {
    case automatic, celsius, fahrenheit
    var id: Self { self }

    func resolved(for locale: Locale) -> TemperatureUnit {
        switch self {
        case .celsius: .celsius
        case .fahrenheit: .fahrenheit
        case .automatic: UnitTemperature(forLocale: locale, usage: .weather) == .fahrenheit ? .fahrenheit : .celsius
        }
    }

    /// Wind follows an explicit choice, km/h with °C and mph with °F. Automatic uses the region's wind unit.
    func windUnit(for locale: Locale) -> UnitSpeed {
        switch self {
        case .automatic: UnitSpeed(forLocale: locale, usage: .wind)
        case .celsius: .kilometersPerHour
        case .fahrenheit: .milesPerHour
        }
    }
}

/// A WMO weather interpretation code, one case per code Open-Meteo documents.
enum WeatherCondition: Int, CaseIterable, Codable {
    case clear = 0, mainlyClear = 1, partlyCloudy = 2, overcast = 3
    case fog = 45, rimeFog = 48
    case lightDrizzle = 51, drizzle = 53, denseDrizzle = 55
    case lightFreezingDrizzle = 56, denseFreezingDrizzle = 57
    case lightRain = 61, rain = 63, heavyRain = 65
    case lightFreezingRain = 66, heavyFreezingRain = 67
    case lightSnow = 71, snow = 73, heavySnow = 75, snowGrains = 77
    case lightShowers = 80, showers = 81, violentShowers = 82
    case lightSnowShowers = 85, heavySnowShowers = 86
    case thunderstorm = 95, thunderstormWithHail = 96, heavyThunderstorm = 97, thunderstormWithHeavyHail = 99
    /// A code Open-Meteo added after this table was written. The forecast still shows, without a sky description.
    case unknown = -1

    init(code: Int) {
        self = WeatherCondition(rawValue: code) ?? .unknown
    }

    var name: String { appearance.name }

    func symbolName(isDay: Bool) -> String { isDay ? appearance.day : appearance.night }

    /// The one table from code to words and SF Symbols, for day and for night.
    private var appearance: (name: String, day: String, night: String) {
        switch self {
        case .clear: ("Clear", "sun.max.fill", "moon.stars.fill")
        case .mainlyClear: ("Mostly Clear", "cloud.sun.fill", "cloud.moon.fill")
        case .partlyCloudy: ("Partly Cloudy", "cloud.sun.fill", "cloud.moon.fill")
        case .overcast: ("Overcast", "cloud.fill", "cloud.fill")
        case .fog: ("Fog", "cloud.fog.fill", "cloud.fog.fill")
        case .rimeFog: ("Freezing Fog", "cloud.fog.fill", "cloud.fog.fill")
        case .lightDrizzle: ("Light Drizzle", "cloud.drizzle.fill", "cloud.drizzle.fill")
        case .drizzle: ("Drizzle", "cloud.drizzle.fill", "cloud.drizzle.fill")
        case .denseDrizzle: ("Heavy Drizzle", "cloud.drizzle.fill", "cloud.drizzle.fill")
        case .lightFreezingDrizzle: ("Light Freezing Drizzle", "cloud.sleet.fill", "cloud.sleet.fill")
        case .denseFreezingDrizzle: ("Heavy Freezing Drizzle", "cloud.sleet.fill", "cloud.sleet.fill")
        case .lightRain: ("Light Rain", "cloud.rain.fill", "cloud.rain.fill")
        case .rain: ("Rain", "cloud.rain.fill", "cloud.rain.fill")
        case .heavyRain: ("Heavy Rain", "cloud.heavyrain.fill", "cloud.heavyrain.fill")
        case .lightFreezingRain: ("Light Freezing Rain", "cloud.sleet.fill", "cloud.sleet.fill")
        case .heavyFreezingRain: ("Heavy Freezing Rain", "cloud.sleet.fill", "cloud.sleet.fill")
        case .lightSnow: ("Light Snow", "cloud.snow.fill", "cloud.snow.fill")
        case .snow: ("Snow", "cloud.snow.fill", "cloud.snow.fill")
        case .heavySnow: ("Heavy Snow", "cloud.snow.fill", "cloud.snow.fill")
        case .snowGrains: ("Snow Grains", "cloud.snow.fill", "cloud.snow.fill")
        case .lightShowers: ("Light Showers", "cloud.sun.rain.fill", "cloud.moon.rain.fill")
        case .showers: ("Showers", "cloud.sun.rain.fill", "cloud.moon.rain.fill")
        case .violentShowers: ("Heavy Showers", "cloud.heavyrain.fill", "cloud.heavyrain.fill")
        case .lightSnowShowers: ("Light Snow Showers", "cloud.snow.fill", "cloud.snow.fill")
        case .heavySnowShowers: ("Heavy Snow Showers", "cloud.snow.fill", "cloud.snow.fill")
        case .thunderstorm: ("Thunderstorm", "cloud.bolt.rain.fill", "cloud.bolt.rain.fill")
        case .thunderstormWithHail: ("Thunderstorm with Hail", "cloud.hail.fill", "cloud.hail.fill")
        case .heavyThunderstorm: ("Heavy Thunderstorm", "cloud.bolt.rain.fill", "cloud.bolt.rain.fill")
        case .thunderstormWithHeavyHail: ("Thunderstorm with Heavy Hail", "cloud.hail.fill", "cloud.hail.fill")
        case .unknown: ("Unknown", "thermometer.medium", "thermometer.medium")
        }
    }
}

struct CurrentWeather: Codable, Equatable {
    var temperature: Temperature
    var feelsLike: Temperature
    var condition: WeatherCondition
    var isDay: Bool
    var wind: WindSpeed?
    var uvIndex: Double?
}

struct HourlyForecast: Codable, Equatable {
    var time: Date
    var temperature: Temperature
    var condition: WeatherCondition
    var isDay: Bool
}

struct DailyForecast: Codable, Equatable {
    /// Midnight at the start of the day, in the forecast's time zone.
    var date: Date
    var condition: WeatherCondition
    var low: Temperature
    var high: Temperature
}

/// One forecast for one place, as fetched at one moment. The page draws only from this.
struct WeatherSnapshot: Codable, Equatable {
    var place: Place
    var fetchedAt: Date
    /// The place's time zone, for its hour and day labels.
    var timeZone: TimeZone
    var current: CurrentWeather
    var hours: [HourlyForecast]
    var days: [DailyForecast]

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// The forecast hours starting with the one under way at `now`.
    func hours(from now: Date, limit: Int) -> ArraySlice<HourlyForecast> {
        hours.drop(while: { $0.time.addingTimeInterval(3600) <= now }).prefix(limit)
    }

    /// The forecast days starting with today, in the place's time zone.
    func days(from now: Date) -> ArraySlice<DailyForecast> {
        let today = calendar.startOfDay(for: now)
        return days.drop(while: { $0.date < today })
    }

    func today(at now: Date) -> DailyForecast? {
        days.first { calendar.isDate($0.date, inSameDayAs: now) }
    }
}

/// Everything the weather page can be showing. Each case carries the weather it can still draw.
enum WeatherState: Equatable {
    case idle
    case loading(previous: WeatherSnapshot?)
    case loaded(WeatherSnapshot)
    case failed(WeatherFailure, previous: WeatherSnapshot?)

    var snapshot: WeatherSnapshot? {
        switch self {
        case .idle: nil
        case .loading(let previous), .failed(_, let previous): previous
        case .loaded(let snapshot): snapshot
        }
    }
}

enum WeatherFailure: Error, Equatable {
    /// No city is chosen and neither the Mac nor the IP location service gave a location.
    case locationUnavailable
    /// The network or a service failed. The reason is the system's or the service's own words.
    case requestFailed(reason: String)
}

enum LocationPermission: Equatable {
    case notDetermined, denied, granted
}

/// Where the forecast's coordinates come from. Exactly one source applies at a time.
enum LocationSource: Equatable {
    /// The city chosen in settings.
    case manual(Place)
    /// The Mac's own location, through CoreLocation.
    case device
    /// A city estimated from the IP address.
    case approximate

    init(manualPlace: Place?, usePreciseLocation: Bool, permission: LocationPermission) {
        if let manualPlace {
            self = .manual(manualPlace)
        } else if usePreciseLocation, permission == .granted {
            self = .device
        } else {
            self = .approximate
        }
    }
}
