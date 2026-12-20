# Mentra

Mentra turns your Mac's notch into a Dynamic Island. It shows what is playing, replaces the volume and brightness HUD, flashes battery, AirPods and Focus changes, has a weather page, and shows what your coding agents are doing. It keeps the files you drag to the notch on a shelf and sends them with AirDrop. It can also equalize each app's sound, put a music card on the lock screen, and unlock your Mac with your face.

## Requirements

- macOS 15 or later, on Apple silicon or Intel. Mentra is built and tested on macOS 27.3 with Xcode 27.3.
- A Mac with a notch. On other displays Mentra draws a small pill at the top center of the screen instead.

## Install

Download `Mentra-<version>.dmg` from the [latest release](https://github.com/httpepo/mentra/releases/latest), open it and drag Mentra to Applications. Apple notarized the app, which is signed with a Developer ID, so macOS opens it without a warning.

With [Homebrew](https://brew.sh), run this command instead:

```bash
brew install --cask httpepo/tap/mentra
```

To update a Homebrew install, run `brew upgrade --cask mentra`. [CHANGELOG.md](CHANGELOG.md) lists the changes in each version.

### Uninstall

1. Under **Settings > Agents**, turn off **Claude Code**. Otherwise Claude Code keeps running Mentra's hook after Mentra is gone.
2. Under **Settings > Face Unlock**, choose **Forget Face and Password…** to delete your saved password and face from the keychain.
3. Quit Mentra and move it to the Trash, or run `brew uninstall --cask mentra`.

To also remove Mentra's settings, caches and Claude Code hook folder, run `brew uninstall --zap --cask mentra` instead.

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
- Swipe sideways with two fingers on the open island to change pages: music, weather, agents and shelf.
- Swipe sideways on the small music island to skip to the next or previous track.
- Drag files from Finder to the notch, then drop them on **Shelf** to keep them, or on **AirDrop** to send them.

## Features

- **Music.** Mentra shows what any app is playing: artwork, title, artist and a progress bar you can drag. Controls include previous, play or pause, next, a left button of your choice (shuffle, repeat or favorite), and an output device menu. Synced lyrics come from LRCLIB. The island takes the color of the artwork and closes a set time after you pause. When an album has Apple Music motion artwork, the music page plays it, muted and looped. Motion artwork needs an Apple Developer account: either enable MusicKit for Mentra's App ID, or paste a developer token under **Settings > Music**.
- **Volume and brightness.** The keys show their level in the notch instead of the system HUD. Option and Shift together make finer steps. Without Accessibility access, Mentra still shows volume changes in the notch, next to the system HUD.
- **Battery, AirPods and Focus.** Mentra flashes charger changes, low battery, AirPods battery levels when they connect, and Focus modes turning on or off. You can switch each overlay off, or hide it while a Focus mode is on.
- **Weather.** The current conditions, the next hours, and a five-day layout, from Open-Meteo.
- **Agents.** Mentra shows what each Claude Code session is doing, flags a session that needs your approval, and brings its terminal forward when you click it.
- **Shelf and AirDrop.** Drag files to the notch, and the island opens into two zones. Files you drop on **Shelf** stay on the Shelf page of the open island, newest first. Click a file there to open it, drag it out to put it anywhere, or right-click it for **Show in Finder**, **AirDrop** and **Remove from Shelf**. Files you drop on **AirDrop** open the system AirDrop window. The shelf holds a reference to each file, never a copy. It follows a file that you move or rename, and it empties when Mentra quits. To stop the zones from opening, turn off **Accept Files Dragged to the Notch** under **Settings > Shelf**.
- **Equalizer.** Each app gets its own six-band curve, with presets, applied live to that app's sound. Mentra follows the app that is playing. Under **Settings > Equalizer**, pick an app and drag its curve.
- **Lock screen.** While your Mac is locked, a card above the password field shows the song, its progress and the playback controls. The card never takes keyboard focus, so typing your password is unaffected.
- **Face Unlock.** At the lock screen, click **Unlock with Face** below the notch. Mentra checks your face with the built-in camera, asks you to blink, and types your saved login password. Face Unlock is off until you enroll your face, save your password and turn it on under **Settings > Face Unlock**.

> **Warning:** A Mac camera has no depth sensor, so a photo or a video of your face might unlock your Mac. Mentra requires a blink and limits Face Unlock to a set time after you lock, at most three failed scans, and only after you have unlocked once with your password since Mentra started. Use Face Unlock only where you trust the people around you.

## Permissions

macOS asks for each permission the first time a feature needs it, never at launch.

| Permission | When macOS asks | Used for |
| --- | --- | --- |
| Accessibility | When you choose **Grant Access…** under **Settings > Overlays** or **Settings > Face Unlock** | Replacing the volume and brightness HUD, and typing your password at the lock screen |
| Camera | When you choose **Allow Camera…** or **Enroll Face…** under **Settings > Face Unlock** | Recognizing your face |
| System audio recording | When you turn on **Equalizer** under **Settings > Equalizer** | Processing the playing app's sound |
| Bluetooth | The first time a Bluetooth audio device becomes the sound output | AirPods battery levels |
| Location | When you turn on **Use Precise Location** under **Settings > Weather** | Weather for your exact position |
| Automation | The first time you open the player while Music or Spotify plays | Shuffle, repeat and favorite in those apps |
| Apple Music | When you choose **Allow Apple Music…** under **Settings > Music** | Finding animated artwork through MusicKit |

Permissions carry over from build to build while the signing certificate stays the same. After a change of certificate, an earlier Accessibility grant stops matching even though System Settings still lists Mentra. To grant it again, run this command, then relaunch Mentra and choose **Grant Access…**:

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
- Two items in your login keychain under the service `app.mentra.faceunlock`: your login password and the measurements of your face. **Forget Face and Password…** under **Settings > Face Unlock** deletes both.

Face images, face measurements and your password never leave your Mac. The equalizer processes sound live and never records it.

## Signing

Both targets sign with the Apple Development certificate of team `2QB643XL72`, so each new build keeps its permissions and its access to Face Unlock's keychain items. Releases are signed with the team's Developer ID Application certificate instead, by `Tools/build-dmg.sh`. To build on a Mac without that certificate, choose your own team, or **Sign to Run Locally**, under **Signing & Capabilities** for the **Mentra** and **MentraBridge** targets. A locally signed app gets a new code identity on every build, so macOS asks again for permissions such as Accessibility, and once more for each new build to read Face Unlock's keychain items.

## Developer tools

| Tool | What it does |
| --- | --- |
| `Tools/build.sh [Debug\|Release]` | Builds the app and prints diagnostics only. |
| `Tools/build-dmg.sh` | Builds the notarized `Mentra-<version>.dmg` of a release and its release notes. See [Release a version](#release-a-version). |
| `Tools/run.sh [path/to/Mentra.app]` | Quits a running Mentra and opens the given build. |
| `Tools/mentra-debug.sh "<command>"` | Sends a command to a running Debug build: `post volume`, `expand`, `page weather`, `snapshot /tmp/island.png`, `state /tmp/state.txt` and more. See `Mentra/App/DebugCommands.swift`. |
| `Tools/snapshot-all.sh <folder>` | Renders every island state of a running Debug build to PNG files. |
| `Tools/NowPlayingProbe` | A silent fake music player. It publishes a track to the system, so you can test Now Playing without audio. |
| `Tools/make-icon.swift` | Redraws the app icon into the asset catalog. |
| `Tools/check-branch-name.sh <branch>` | Fails unless a branch is `main` or `<type>/<what-it-changes>`, such as `feat/shelf-airdrop`, with the type `feat`, `fix`, `chore` or `epic`. It also rejects the random name a Claude Code session starts with. The pre-push hook in `.githooks` and the **Branch name** check on pull requests run it. To turn on the hook, run `git config core.hooksPath .githooks` once per clone. |
| `Tools/test-check-branch-name.sh` | Tests `Tools/check-branch-name.sh` on the branches of past pull requests and on names it must accept. The **Branch name** check runs it first. |

[ARCHITECTURE.md](ARCHITECTURE.md) explains how the island works and why it is built that way.

## Release a version

A release needs a Developer ID Application certificate of team `2QB643XL72` in your login keychain, and a notary profile saved with `xcrun notarytool store-credentials`.

1. Set `MARKETING_VERSION` of both targets to the new version, such as `1.1.0`.
2. In `CHANGELOG.md`, move the entries under **Unreleased** to a new section `## [1.1.0] - <date>`, and add the links of the new version at the bottom.
3. Commit, then tag the commit:

   ```bash
   git tag -a v1.1.0 -m "Mentra 1.1.0"
   ```

4. Build the disk image:

   ```bash
   MENTRA_NOTARY_PROFILE=<profile> Tools/build-dmg.sh
   ```

   The script stops before it builds when the tree has changes, when `HEAD` is not the tag, when the certificate or the profile is missing, or when `CHANGELOG.md` has no entry for the version. It writes `build/Mentra-1.1.0.dmg` and `build/release/release-notes.md`, and prints the SHA-256 of the disk image.
5. Push the commit and the tag, then publish the release:

   ```bash
   gh release create v1.1.0 build/Mentra-1.1.0.dmg --title "Mentra 1.1.0" --notes-file build/release/release-notes.md --verify-tag
   ```

The cask in [httpepo/homebrew-tap](https://github.com/httpepo/homebrew-tap) follows the new release within six hours. To update it at once, run `gh workflow run update-casks.yml --repo httpepo/homebrew-tap`.

## License

Mentra is free software under the [GNU General Public License v3.0](LICENSE). You can use, study, share and change it. A changed version that you distribute must stay under the same license and come with its source code. The SFace face recognition model keeps its own license, Apache 2.0, as [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) describes.
