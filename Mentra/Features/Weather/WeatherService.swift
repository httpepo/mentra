import Foundation
import Observation

extension Prefs {
    static let weatherPageEnabled = PrefKey("weather.pageEnabled", true)
    static let weatherUsePreciseLocation = PrefKey("weather.usePreciseLocation", false)
    static let weatherUnits = PrefKey("weather.units", UnitsPreference.automatic)
    static let weatherDetailedLayout = PrefKey("weather.detailedLayout", false)
    static let weatherManualCity = PrefKey("weather.manualCity", "")
}

extension UnitsPreference: PrefValue {}

struct WeatherConfig: Equatable {
    var isEnabled: Bool
    var usePreciseLocation: Bool
    var manualPlace: Place?

    static var current: WeatherConfig {
        WeatherConfig(isEnabled: Prefs.get(Prefs.weatherPageEnabled),
                      usePreciseLocation: Prefs.get(Prefs.weatherUsePreciseLocation),
                      manualPlace: try? JSONDecoder().decode(Place.self, from: Data(Prefs.get(Prefs.weatherManualCity).utf8)))
    }
}

struct ResolvedLocation: Equatable {
    var source: LocationSource
    var place: Place
    var date: Date
}

@MainActor
@Observable
final class WeatherService {
    private(set) var state: WeatherState = .idle
    private(set) var config = WeatherConfig.current
    private(set) var location: ResolvedLocation?

    private let locator = DeviceLocator()
    private let session: URLSession
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var loadedSource: LocationSource?
    @ObservationIgnored private var lastAttempt = Date.distantPast

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
    }

    func start() {
        guard observers.isEmpty else { return }
        observe(UserDefaults.didChangeNotification) { $0.apply(.current) }
        observe(Permissions.didRefresh) { $0.reloadFromNewSource() }
        if let cached = Self.loadCache() { state = .loaded(cached) }
        if config.isEnabled { resume() }
    }

    func refresh() {
        guard config.isEnabled, refreshTask == nil else { return }
        reload()
    }

    func pageAppeared() {
        let now = Date.now
        let age = state.snapshot.map { now.timeIntervalSince($0.fetchedAt) } ?? .infinity
        guard age > 15 * 60, now.timeIntervalSince(lastAttempt) > 60 else { return }
        refresh()
    }

    func setUsePreciseLocation(_ on: Bool) {
        Prefs.set(Prefs.weatherUsePreciseLocation, on)
        apply(.current)
    }

    func setManualPlace(_ place: Place?) {
        let json = place.flatMap { try? JSONEncoder().encode($0) }.map { String(decoding: $0, as: UTF8.self) }
        Prefs.set(Prefs.weatherManualCity, json ?? "")
        apply(.current)
    }

    func searchCities(named name: String) async throws -> [Place] {
        let language = Locale.current.language.languageCode?.identifier ?? "en"
        return try WeatherAPI.parseCitySearch(await fetch(WeatherAPI.citySearchURL(for: name, language: language)))
    }

    var source: LocationSource {
        LocationSource(manualPlace: config.manualPlace,
                       usesDevice: config.usePreciseLocation && Permission.location.isAllowed)
    }

    private func observe(_ name: Notification.Name, _ handler: @escaping @MainActor (WeatherService) -> Void) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { handler(self) } }
        })
    }

    private func apply(_ new: WeatherConfig) {
        guard new != config else { return }
        let old = config
        config = new
        if new.usePreciseLocation, !old.usePreciseLocation, Permission.location.status == .notAsked {
            Permission.location.allow()
        }
        if !new.isEnabled {
            pause()
        } else if !old.isEnabled {
            resume()
        } else {
            reloadFromNewSource()
        }
    }

    private func reloadFromNewSource() {
        if config.isEnabled, source != loadedSource { reload() }
    }

    private func resume() {
        timer?.cancel()
        timer = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30 * 60)) } catch { return }
                self?.refresh()
            }
        }
        reload()
    }

    private func pause() {
        timer?.cancel()
        timer = nil
        refreshTask?.cancel()
        refreshTask = nil
        if case .loading(let previous) = state { state = previous.map(WeatherState.loaded) ?? .idle }
    }

    private func reload() {
        refreshTask?.cancel()
        loadedSource = source
        lastAttempt = .now
        state = .loading(previous: state.snapshot)
        refreshTask = Task {
            let result = await fetchWeather()
            guard !Task.isCancelled else { return }
            refreshTask = nil
            switch result {
            case .success(let snapshot):
                state = .loaded(snapshot)
                Self.save(snapshot)
            case .failure(let failure):
                state = .failed(failure, previous: state.snapshot)
            }
        }
    }

    private func fetchWeather() async -> Result<WeatherSnapshot, WeatherFailure> {
        do {
            let place = try await locate()
            let data = try await fetch(WeatherAPI.forecastURL(for: place.coordinate))
            return .success(try WeatherAPI.parseForecast(data, for: place, fetchedAt: .now))
        } catch let failure as WeatherFailure {
            return .failure(failure)
        } catch {
            return .failure(.requestFailed(reason: error.localizedDescription))
        }
    }

    private func locate() async throws -> Place {
        let source = source
        if case .manual(let place) = source {
            location = ResolvedLocation(source: source, place: place, date: .now)
            return place
        }
        if let location, location.source == source, Date.now.timeIntervalSince(location.date) < 10 * 60 {
            return location.place
        }
        if source == .device, let place = try? await locator.currentPlace() {
            location = ResolvedLocation(source: .device, place: place, date: .now)
            return place
        }
        do {
            let place = try await WeatherAPI.parseApproximateLocation(fetch(WeatherAPI.approximateLocationURL))
            location = ResolvedLocation(source: .approximate, place: place, date: .now)
            return place
        } catch is WeatherAPIError {
            throw WeatherFailure.locationUnavailable
        }
    }

    private func fetch(_ url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        return try WeatherAPI.validate(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    private static let cacheFile = URL.cachesDirectory
        .appending(path: Bundle.main.bundleIdentifier ?? "app.mentra.Mentra", directoryHint: .isDirectory)
        .appending(path: "weather.json", directoryHint: .notDirectory)

    private static func loadCache() -> WeatherSnapshot? {
        guard let data = try? Data(contentsOf: cacheFile) else { return nil }
        return try? JSONDecoder().decode(WeatherSnapshot.self, from: data)
    }

    private static func save(_ snapshot: WeatherSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: cacheFile.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? data.write(to: cacheFile, options: .atomic)
    }
}
