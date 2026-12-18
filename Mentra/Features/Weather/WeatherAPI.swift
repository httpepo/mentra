import Foundation

/// The services the weather feature calls, and the parsers that turn their JSON into Mentra's types.
/// Every check on a response happens here, so code past these functions trusts what it gets.
enum WeatherAPI {
    static let approximateLocationURL = URL(string: "https://ipapi.co/json/")!

    static func forecastURL(for coordinate: Coordinate) -> URL {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", coordinate.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", coordinate.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,weather_code,is_day,wind_speed_10m,uv_index"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "5"),
            URLQueryItem(name: "temperature_unit", value: "celsius"),
            URLQueryItem(name: "wind_speed_unit", value: "kmh"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
        ]
        return components.url!
    }

    static func citySearchURL(for name: String, language: String) -> URL {
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        components.queryItems = [
            URLQueryItem(name: "name", value: name),
            URLQueryItem(name: "count", value: "8"),
            URLQueryItem(name: "language", value: language),
            URLQueryItem(name: "format", value: "json"),
        ]
        return components.url!
    }

    /// Returns the body of a successful response, or throws the reason the service gave for failing.
    static func validate(_ data: Data, status: Int) throws -> Data {
        guard (200..<300).contains(status) else {
            let body = try? JSONDecoder().decode(ErrorBody.self, from: data)
            throw WeatherAPIError(body?.reason ?? "The server answered with status \(status).")
        }
        return data
    }

    static func parseForecast(_ data: Data, for place: Place, fetchedAt: Date) throws -> WeatherSnapshot {
        let response = try decode(ForecastResponse.self, from: data)
        guard let timeZone = TimeZone(identifier: response.timezone) ?? TimeZone(secondsFromGMT: response.utc_offset_seconds) else {
            throw WeatherAPIError("The forecast is in an unknown time zone, \(response.timezone).")
        }
        let current = response.current
        let hourly = response.hourly
        let daily = response.daily
        guard [hourly.temperature_2m.count, hourly.weather_code.count, hourly.is_day.count].allSatisfy({ $0 == hourly.time.count }),
              [daily.weather_code.count, daily.temperature_2m_max.count, daily.temperature_2m_min.count].allSatisfy({ $0 == daily.time.count })
        else {
            throw WeatherAPIError("The forecast's lists have different lengths.")
        }

        let hours = hourly.time.indices.compactMap { index -> HourlyForecast? in
            guard let temperature = hourly.temperature_2m[index], let code = hourly.weather_code[index],
                  let isDay = hourly.is_day[index] else { return nil }
            return HourlyForecast(time: Date(timeIntervalSince1970: hourly.time[index]),
                                  temperature: Temperature(celsius: temperature),
                                  condition: WeatherCondition(code: code),
                                  isDay: isDay != 0)
        }
        let days = daily.time.indices.compactMap { index -> DailyForecast? in
            guard let code = daily.weather_code[index], let high = daily.temperature_2m_max[index],
                  let low = daily.temperature_2m_min[index] else { return nil }
            return DailyForecast(date: Date(timeIntervalSince1970: daily.time[index]),
                                 condition: WeatherCondition(code: code),
                                 low: Temperature(celsius: low),
                                 high: Temperature(celsius: high))
        }

        return WeatherSnapshot(
            place: place,
            fetchedAt: fetchedAt,
            timeZone: timeZone,
            current: CurrentWeather(temperature: Temperature(celsius: current.temperature_2m),
                                    feelsLike: Temperature(celsius: current.apparent_temperature),
                                    condition: WeatherCondition(code: current.weather_code),
                                    isDay: current.is_day != 0,
                                    wind: current.wind_speed_10m.map(WindSpeed.init(kilometersPerHour:)),
                                    uvIndex: current.uv_index),
            hours: hours,
            days: days)
    }

    static func parseCitySearch(_ data: Data) throws -> [Place] {
        let response = try decode(CitySearchResponse.self, from: data)
        return (response.results ?? []).map {
            Place(name: $0.name, region: $0.admin1, country: $0.country,
                  coordinate: Coordinate(latitude: $0.latitude, longitude: $0.longitude))
        }
    }

    static func parseApproximateLocation(_ data: Data) throws -> Place {
        let response = try decode(IPLocationResponse.self, from: data)
        if response.error == true {
            throw WeatherAPIError("The IP location service refused the lookup: \(response.reason ?? "no reason given").")
        }
        guard let latitude = response.latitude, let longitude = response.longitude else {
            throw WeatherAPIError("The IP location service did not return coordinates.")
        }
        let name = [response.city, response.region, response.country_name].compactMap { $0 }.first { !$0.isEmpty }
        return Place(name: name ?? "Approximate Location", region: response.region, country: response.country_name,
                     coordinate: Coordinate(latitude: latitude, longitude: longitude))
    }

    private static func decode<Response: Decodable>(_ type: Response.Type, from data: Data) throws -> Response {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw WeatherAPIError("The weather service sent a response Mentra can't read.")
        }
    }
}

struct WeatherAPIError: LocalizedError, Equatable {
    let message: String

    init(_ message: String) { self.message = message }

    var errorDescription: String? { message }
}

// MARK: - Wire formats, named exactly as the services name their fields

private struct ErrorBody: Decodable {
    let reason: String?
}

private struct ForecastResponse: Decodable {
    let timezone: String
    let utc_offset_seconds: Int
    let current: Current
    let hourly: Hourly
    let daily: Daily

    struct Current: Decodable {
        let temperature_2m: Double
        let apparent_temperature: Double
        let weather_code: Int
        let is_day: Int
        let wind_speed_10m: Double?
        let uv_index: Double?
    }

    struct Hourly: Decodable {
        let time: [TimeInterval]
        let temperature_2m: [Double?]
        let weather_code: [Int?]
        let is_day: [Int?]
    }

    struct Daily: Decodable {
        let time: [TimeInterval]
        let weather_code: [Int?]
        let temperature_2m_max: [Double?]
        let temperature_2m_min: [Double?]
    }
}

private struct CitySearchResponse: Decodable {
    /// Missing, not empty, when nothing matches.
    let results: [Result]?

    struct Result: Decodable {
        let name: String
        let latitude: Double
        let longitude: Double
        let admin1: String?
        let country: String?
    }
}

private struct IPLocationResponse: Decodable {
    let error: Bool?
    let reason: String?
    let city: String?
    let region: String?
    let country_name: String?
    let latitude: Double?
    let longitude: Double?
}
