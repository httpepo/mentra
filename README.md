# Mentra

Mentra turns your Mac's notch into a Dynamic Island. It shows what is playing, replaces the volume and brightness HUD, flashes battery, AirPods and Focus changes, has a weather page, and shows what your coding agents are doing.

## Requirements

- macOS 15 or later. Mentra is built and tested on macOS 27.3 with Xcode 27.3.
- A Mac with a notch. On other displays Mentra draws a small pill at the top center of the screen instead.

## Build and run

1. Open `Mentra.xcodeproj` in Xcode.
2. Select the **Mentra** scheme and **My Mac** as the destination.
3. Choose **Product > Run**.

To build from a terminal instead, run these commands from the repository root:

```bash
Tools/build.sh
```

```bash
Tools/run.sh
```

`Tools/build.sh` uses the Xcode at `/Applications/Xcode.app` even when `xcode-select` points at the Command Line Tools. It prints only warnings, errors and the result.

Mentra is a menu bar app. It has no Dock icon. Open its settings from the menu bar icon, by right-clicking the island, or by opening Mentra again while it runs.

## Use the island

- Hover over the notch to open the island, or click it when **Expand on Hover** is off. Click again or move away to close it.
- Swipe sideways with two fingers on the open island to change pages: music, weather and agents.
- Swipe sideways on the small music island to skip to the next or previous track.

## Features

- **Music.** Mentra shows what any app is playing: artwork, title, artist and a progress bar you can drag. Controls include previous, play or pause, next, a left button of your choice (shuffle, repeat or favorite), and an output device menu. Synced lyrics come from LRCLIB. The island takes the color of the artwork and closes a set time after you pause. When an album has Apple Music motion artwork, the music page plays it, muted and looped. Motion artwork needs an Apple Developer account: either enable MusicKit for Mentra's App ID, or paste a developer token under **Settings > Music**.
- **Volume and brightness.** The keys show their level in the notch instead of the system HUD. Option and Shift together make finer steps. Without Accessibility access, Mentra still shows volume changes in the notch, next to the system HUD.
- **Battery, AirPods and Focus.** Mentra flashes charger changes, low battery, AirPods battery levels when they connect, and Focus modes turning on or off. You can switch each overlay off, or hide it while a Focus mode is on.
- **Weather.** The current conditions, the next hours, and a five-day layout, from Open-Meteo.
- **Agents.** Mentra shows what each Claude Code session is doing, flags a session that needs your approval, and brings its terminal forward when you click it.

## Permissions

macOS asks for each permission the first time a feature needs it, never at launch.

| Permission | When macOS asks | Used for |
| --- | --- | --- |
| Accessibility | When you choose **Grant Access…** under **Settings > Overlays** | Replacing the volume and brightness HUD |
| Bluetooth | The first time a Bluetooth audio device becomes the sound output | AirPods battery levels |
| Location | When you turn on **Use Precise Location** under **Settings > Weather** | Weather for your exact position |
| Automation | The first time you open the player while Music or Spotify plays | Shuffle, repeat and favorite in those apps |

A locally signed build changes its code identity on every build, so an earlier Accessibility grant stops matching even though System Settings still lists Mentra. To grant it again, run this command, then relaunch Mentra and choose **Grant Access…**:

```bash
tccutil reset Accessibility app.mentra.Mentra
```

## Privacy

Mentra contacts these services:

| Service | When | What it receives |
| --- | --- | --- |
| `api.open-meteo.com` | The weather page is on | Your coordinates, rounded to about 1 km |
| `ipapi.co` | The weather page is on, **Use Precise Location** is off, and no city is chosen | Your IP address, to estimate your city |
| `geocoding-api.open-meteo.com` | You search for a city | The name you type |
| `lrclib.net` | **Show Lyrics** is on | The title, artist, album and length of the song |
| `api.music.apple.com` | **Animated Artwork** is on and MusicKit or a developer token works | The title and artist of the song |

Mentra writes these files:

- `~/.claude/settings.json`, only when you turn on **Claude Code** under **Settings > Agents**. Before the first change, Mentra saves the original as `settings.json.mentra-backup`. Turning the setting off removes exactly Mentra's entries.
- `~/Library/Application Support/Mentra/agent/`, which holds the hook script and the events it hands to Mentra.
- `weather.json` in Mentra's cache folder, so the last forecast shows at once after a restart.

## Signing

The project signs to run locally, so it builds without an Apple developer account. A locally signed app gets a new code identity on every build, and macOS then asks again for permissions such as Accessibility. To keep permissions across builds, or to share the app, choose your team under **Signing & Capabilities** for the **Mentra** target.

## Developer tools

| Tool | What it does |
| --- | --- |
| `Tools/build.sh [Debug\|Release]` | Builds the app and prints diagnostics only. |
| `Tools/run.sh [path/to/Mentra.app]` | Quits a running Mentra and opens the given build. |
| `Tools/mentra-debug.sh "<command>"` | Sends a command to a running Debug build: `post volume`, `expand`, `page weather`, `snapshot /tmp/island.png`, `state /tmp/state.txt` and more. See `Mentra/App/DebugCommands.swift`. |
| `Tools/snapshot-all.sh <folder>` | Renders every island state of a running Debug build to PNG files. |
| `Tools/NowPlayingProbe` | A silent fake music player. It publishes a track to the system, so you can test Now Playing without audio. |
| `Tools/make-icon.swift` | Redraws the app icon into the asset catalog. |

[ARCHITECTURE.md](ARCHITECTURE.md) explains how the island works and why it is built that way.
