import SwiftUI

struct WeatherSettingsPane: View {
    let service: WeatherService
    @AppStorage(Prefs.weatherPageEnabled) private var pageEnabled: Bool
    @AppStorage(Prefs.weatherUnits) private var units: UnitsPreference
    @AppStorage(Prefs.weatherDetailedLayout) private var detailedLayout: Bool

    var body: some View {
        Form {
            Section {
                Toggle("Show Weather Page", isOn: $pageEnabled)
                Picker("Units", selection: $units) {
                    ForEach(UnitsPreference.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Detailed Layout", isOn: $detailedLayout)
            } footer: {
                Text("The detailed layout shows the next five days instead of the next few hours.")
            }

            Section {
                Toggle("Use Precise Location", isOn: Binding(get: { service.config.usePreciseLocation },
                                                             set: { service.setUsePreciseLocation($0) }))
                if service.config.usePreciseLocation {
                    LocationPermissionRow(service: service)
                }
            } header: {
                Text("Location")
            } footer: {
                Text(locationExplanation)
            }

            CitySection(service: service)
        }
        .formStyle(.settings)
    }

    private var locationExplanation: String {
        switch service.source {
        case .manual(let place):
            return "Showing the weather for \(place.name), the city chosen below."
        case .device:
            return "Mentra uses this Mac's location."
        case .approximate:
            let city = service.location.flatMap { $0.source == .approximate ? " Right now it estimates \($0.place.name)." : nil }
            return "Mentra estimates your city from your IP address, which can be wrong, for example on a VPN.\(city ?? "")"
        }
    }
}

private struct LocationPermissionRow: View {
    let service: WeatherService

    var body: some View {
        LabeledContent("Permission") {
            switch service.permission {
            case .granted:
                Text("Allowed").foregroundStyle(SettingsPalette.note)
            case .notDetermined:
                Button("Allow Location Access…") { service.requestLocationPermission() }
            case .denied:
                HStack {
                    Text("Denied").foregroundStyle(SettingsPalette.note)
                    Button("Open System Settings…") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!)
                    }
                }
            }
        }
    }
}

private struct CitySection: View {
    let service: WeatherService
    @State private var query = ""
    @State private var search = CitySearch.idle

    var body: some View {
        Section {
            if let place = service.config.manualPlace {
                LabeledContent {
                    Button("Use My Location") { service.setManualPlace(nil) }
                } label: {
                    Text(place.name)
                    Text(place.detail).foregroundStyle(SettingsPalette.note)
                }
            }
            TextField("Search", text: $query, prompt: Text("City name"))
                .task(id: query) { await runSearch() }
            switch search {
            case .idle:
                EmptyView()
            case .searching:
                ProgressView().controlSize(.small)
            case .results(let places) where places.isEmpty:
                Text("No cities match “\(query)”.").foregroundStyle(SettingsPalette.note)
            case .results(let places):
                ForEach(places, id: \.self) { place in
                    Button { choose(place) } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(place.name)
                            Text(place.detail).font(.caption).foregroundStyle(SettingsPalette.note)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            case .failed(let reason):
                Text(reason).foregroundStyle(SettingsPalette.note)
            }
        } header: {
            Text("City")
        } footer: {
            Text("A city chosen here is used instead of your location.")
        }
    }

    private func runSearch() async {
        let name = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count >= 2 else {
            search = .idle
            return
        }
        do {
            try await Task.sleep(for: .milliseconds(300))
            search = .searching
            search = .results(try await service.searchCities(named: name))
        } catch {
            if !Task.isCancelled { search = .failed(error.localizedDescription) }
        }
    }

    private func choose(_ place: Place) {
        service.setManualPlace(place)
        query = ""
    }
}

private enum CitySearch {
    case idle
    case searching
    case results([Place])
    case failed(String)
}

private extension UnitsPreference {
    var title: String {
        switch self {
        case .automatic:
            "Automatic (\(resolved(for: .autoupdatingCurrent) == .fahrenheit ? "°F" : "°C"))"
        case .celsius:
            "Celsius (°C)"
        case .fahrenheit:
            "Fahrenheit (°F)"
        }
    }
}
