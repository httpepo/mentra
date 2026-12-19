# Weather

The Weather page shows the current conditions for a city (temperature, condition, high and low, feels-like), the next hours, and the wind, from Open-Meteo. The city comes from the precise location, a city the user chose, or the city of the Mac's IP address. Each forecast is saved, so the next launch shows it at once.

## Sub-features

- `weather-page` adds the Weather page while the page is on (the default) and shows the city, temperature, condition, high and low, feels-like, an hourly row starting at `Now`, the wind, and the UV index during the day.
- `weather-city` fetches the forecast for a chosen city, with no IP lookup.
- `weather-cache` saves each forecast to `weather.json` in Mentra's Caches folder and shows it at the next launch.
- `weather-units` shows Celsius or Fahrenheit, or follows the region (`automatic`).
- `weather-detailed` shows the five-day layout.
- `weather-off` removes the page when the user turns it off.
- `weather-precise` uses the Mac's precise location.

## How to get to it (user POV)

- Hover over the notch and swipe to the Weather page.
- Under **Settings > Weather**, search for a city, choose units, turn on the detailed layout or **Use Precise Location**, or turn the page off.

## Driving it with mentra-verify

Preconditions:

- The Mac reaches `api.open-meteo.com`.
- A run launched with a city and fixed units:

```bash
mentra-verify launch --seed weather.manualCity -string '{"name":"Cupertino","region":"California","country":"United States","coordinate":{"latitude":37.323,"longitude":-122.032}}' --seed weather.units -string celsius
```

- `mentra-verify doctor` exits 0, and `mentra-verify expect idle 45` succeeds.

- **Forecast fetched (real path).** Run `source build/verify/current/run.env`, then `ls "$HOME_DIR/Library/Caches/app.mentra.Mentra.verify/weather.json"`. The file appears within a few seconds of launch. `grep -o '"name":"Cupertino"' "$HOME_DIR/Library/Caches/app.mentra.Mentra.verify/weather.json"` finds the seeded city.
- **Page shows the city.** Run `mentra-verify cmd expand`, `mentra-verify cmd "page weather"`, `mentra-verify expect expanded.weather 5` and `mentra-verify snapshot weather-page`. The header reads `Weather`. The page shows `Cupertino`, a temperature in °C, a condition, `H:` and `L:`, `Feels like`, an hourly row starting with `Now`, and the wind in km/h (and the UV index during the day).
- **Detailed layout.** Stop, then launch again with the same seeds plus `--seed weather.detailedLayout -bool true`. Repeat the page steps, and take `mentra-verify snapshot weather-detailed`. Instead of the hourly row, the page shows five rows from `Today` onward, each with a low, a high and a range bar.
- **Page off.** Stop, then launch with `--seed weather.pageEnabled -bool false`. Run `mentra-verify cmd expand`, `mentra-verify cmd "page weather"` and `mentra-verify state weather-off`. The state reads `presentation=expanded.nowPlaying`, and no `weather.json` appears in the run's Caches.

## Gotchas

- Without `weather.manualCity`, the copy asks `ipapi.co` for the city of the user's IP address. Always seed a city.
- `units` set to `automatic` follow the region of the Mac, so assertions on °C or °F need `weather.units` seeded.
- Mentra fetches at launch, every 30 minutes, and when the page shows weather older than 15 minutes. It retries a failing fetch at most once a minute, so a network failure needs a fresh launch to retry quickly.
- `weather-precise` needs Location access, which asks the user. Not verifiable with the copy.
