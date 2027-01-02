# Mentra

Mentra turns your Mac's notch into a Dynamic Island. It shows what is playing, replaces the volume and brightness HUD, flashes battery, AirPods and Focus changes, shows your day from the Calendar app, has a weather page, and shows what your coding agents are doing. It keeps the files you drag to the notch on a shelf and sends them with AirDrop. It can also keep what you copy, equalize each app's sound, put a music card on the lock screen, and unlock your Mac with your face.

## Requirements

- macOS 15 or later, on Apple silicon or Intel. Mentra is built and tested on macOS 27.3 with Xcode 27.3.
- A Mac with a notch. On other displays Mentra draws a small pill at the top center of the screen instead.

## Install

Download `Mentra-<version>.dmg` from the [latest release](https://github.com/httpepo/mentra/releases/latest), open it and drag Mentra to Applications. Apple notarized the app, which is signed with a Developer ID, so macOS opens it without a warning.

With [Homebrew](https://brew.sh), run this command instead:

```bash
brew install --cask httpepo/tap/mentra
```

### Update

Mentra looks for a new version on GitHub when it starts, every six hours after that, and each time you open Settings. When there is one, the menu bar menu shows an item such as **Update to Mentra 1.5.0…**, which opens **Settings > About**. There, **Update** downloads the new version and checks it, and **Restart Now** installs it and opens Mentra again. The restart empties the shelf, as quitting does. Mentra installs only a version that the same developer signed.

A Homebrew install updates the same way, and `brew upgrade --cask mentra` still works. Mentra 1.3.0 and earlier cannot update themselves. Update them with that command, or install the new disk image over them.

[CHANGELOG.md](CHANGELOG.md) lists the changes in each version.

### Uninstall

1. Under **Settings > Agents**, turn off **Claude Code**. Otherwise Claude Code keeps running Mentra's hook after Mentra is gone.
2. Under **Settings > Face Unlock**, choose **Forget Face and Password…** to delete your saved password and face from the keychain.
3. If you connected Last.fm, choose **Disconnect** under **Settings > Music > Last.fm** to delete its sign-in from the keychain.
4. If you turned on **Keep What You Copy**, choose **Delete All Copies…** under **Settings > Clipboard** to delete the copies and their key in the keychain.
5. Quit Mentra and move it to the Trash, or run `brew uninstall --cask mentra`.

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
- Swipe sideways with two fingers on the open island to change pages: music, calendar, weather, agents, shelf and clipboard.
- Swipe sideways on the small music island to skip to the next or previous track.
- While the open island shows the music page, keys control the player. Space plays or pauses. Command-Right Arrow and Command-Left Arrow skip to the next or previous song, and Command-Up Arrow and Command-Down Arrow change the volume. Esc goes back from the queue to the song, then closes the island. The app you are using stays in front, but the keys you press go to the island until it closes. To change or turn off the shortcuts, use **Settings > Music > Keyboard Shortcuts**.
- Drag files from Finder to the notch, then drop them on **Shelf** to keep them, or on **AirDrop** to send them.
- The island stays at the notch while you move between desktops and apps in full screen. To hide it over apps in full screen, turn on **Hide in Full Screen** under **Settings > General**.

## Features

- **Music.** Mentra shows what any app is playing: artwork, title, artist and a progress bar you can drag. Controls include shuffle, repeat, previous, play or pause, next, and an output device menu. Shuffle and repeat work in Music and Spotify, and each button is lit in the song's color while its mode is on. In Music, each click on repeat goes from off to all songs to one song. Right-click either button for every option the playing app has, and to show favorite instead of shuffle. Click the artwork to open the app that plays the song. When Mentra can't tell which app that is, the artwork opens the **Default Music App** you choose under **Settings > Music**, as does the button on the empty music page. In Music, a badge after the artist shows **Lossless**, **Hi-Res Lossless** or **Dolby Atmos**. While AutoMix mixes one song into the next, an **AutoMix** badge appears, the next song's artwork sweeps in, a ring turns around the artwork, and the level bars of the small island ripple. Synced lyrics come from LRCLIB. The island takes the color of the artwork and closes a set time after you pause. When an album has Apple Music motion artwork, the music page plays it, muted and looped. Motion artwork needs an Apple Developer account: either enable MusicKit for Mentra's App ID, or paste a developer token under **Settings > Music**.
- **Queue.** When the playing app shares its queue, as Music does, the queue button beside the output menu lists the songs after the current one. Double-click a song to play it, drag it to move it, or point at it and click its remove button. Right-click a song for **Play Now**, **Play Next** and **Remove from Queue**. About 10 seconds before a song ends, or before AutoMix starts to mix it into the next one, an **Up Next** card shows the next song and counts down the seconds. You can turn the card off under **Settings > Overlays**.
- **Last.fm.** Mentra scrobbles the songs you play to your Last.fm account, with the API key and shared secret of your own Last.fm API account. See [Scrobble to Last.fm](#scrobble-to-lastfm).
- **Volume and brightness.** The keys show their level in the notch instead of the system HUD. Option and Shift together make finer steps. Without the [permission to control your Mac](#let-mentra-control-your-mac), Mentra still shows volume changes in the notch, next to the system HUD.
- **Battery, AirPods and Focus.** Mentra flashes charger changes, low battery, AirPods battery levels when they connect, and Focus modes turning on or off. You can switch each overlay off, or hide it while a Focus mode is on.
- **Calendar.** The Calendar page shows the events of one day beside the month. The events come from the Calendar app, so any account you added to your Mac appears, such as iCloud, Google or Exchange. Click a day to see it, click an event for its details, and click the month's name to return to today. An event with a Google Meet, Zoom, Teams, Webex or FaceTime link has a **Join** button in its details, and in the list from 10 minutes before it starts. To add an event, click the plus button and type a sentence in English, Portuguese or Spanish, such as `Lunch tomorrow at 1pm` or `Reunião segunda às 10h`. The page shows the title, date and time it understood before you add it. While the notch is closed, it counts down the last 10 minutes before an event, then shows a ring with the time that is left. When music plays too, the notch shows whichever started last. Under **Settings > Calendar** you can add your reminders, hide single calendars, or turn the page off.
- **Weather.** The current conditions, the next hours, and a five-day layout, from Open-Meteo.
- **Agents.** Mentra shows what each Claude Code session is doing, flags a session that needs your approval, and brings its terminal forward when you click it.
- **Shelf and AirDrop.** Drag files to the notch, and the island opens into two zones. Files you drop on **Shelf** stay on the Shelf page of the open island, newest first. Click a file there to open it, drag it out to put it anywhere, or right-click it for **Show in Finder**, **AirDrop** and **Remove from Shelf**. Files you drop on **AirDrop** open the system AirDrop window. The shelf holds a reference to each file, never a copy. It follows a file that you move or rename, and it empties when Mentra quits. To stop the zones from opening, turn off **Accept Files Dragged to the Notch** under **Settings > Shelf**.
- **Clipboard.** Turn on **Keep What You Copy** under **Settings > Clipboard**. From then on, the text, links, images and files you copy show up on the Clipboard page of the open island, newest first. Click a copy to paste it where you are typing. Pasting needs the [permission to control your Mac](#let-mentra-control-your-mac). Without it, the click puts the copy back on the clipboard, and you press Command-V yourself. Point at a copy to pin or remove it, drag it into a document, or right-click it for **Copy**, **Open Link** or **Show in Finder**. A click pastes text with its formatting, and a drag carries only the words. Pinned copies come first and stay until you remove them. Of the others, Mentra keeps the newest 50, or as many as you choose. **Clear** removes all but the pinned ones. Mentra skips what password apps copy, what you copy in a private browser window, and what Chrome extensions copy. A password manager inside Safari or another browser cannot be told from a web page, so copy those passwords from its app. Mentra forgets a copy when its app wipes the clipboard. It also skips copies that come from your iPhone, and copies of more than 50 MB.
- **Equalizer.** Each app gets its own six-band curve, with presets, applied live to that app's sound. Mentra follows the app that is playing. Under **Settings > Equalizer**, pick an app and drag its curve.
- **Lock screen.** While your Mac is locked, a card above the password field shows the song, its progress and the playback controls. The card never takes keyboard focus, so typing your password is unaffected.
- **Face Unlock.** At the lock screen, click **Unlock with Face** below the notch. Mentra checks your face with the built-in camera, asks you to blink, and types your saved login password. Face Unlock is off until you enroll your face, save your password and turn it on under **Settings > Face Unlock**.

> **Warning:** A Mac camera has no depth sensor, so a photo or a video of your face might unlock your Mac. Mentra requires a blink and limits Face Unlock to a set time after you lock, at most three failed scans, and only after you have unlocked once with your password since Mentra started. Use Face Unlock only where you trust the people around you.

### Scrobble to Last.fm

Mentra sends Last.fm each song as it starts, and scrobbles the song once it has played for half its length or 4 minutes, whichever comes first. Only time spent playing counts. Songs of 30 seconds or less, and songs without a known length or an artist, never scrobble.

1. Create an API account on [Last.fm's API account page](https://www.last.fm/api/account/create).
2. Under **Settings > Music > Last.fm**, paste its **API Key** and **Shared Secret**, then click **Connect…**.
3. Approve Mentra on the Last.fm page that opens in your browser, within 2 minutes.

**Scrobble From** chooses the apps whose songs count: **Music Only**, **Music and Spotify** or **Any App**. **Music Only** is the default. Mentra scrobbles only songs the island shows, so the **Source** setting applies first. Spotify can scrobble to Last.fm by itself, so choosing Spotify here may count its songs twice. Scrobbles that Last.fm can't take for now wait in memory, and are lost if Mentra quits first. **Disconnect** deletes your Last.fm session and shared secret from your keychain, and drops the scrobbles still waiting. To connect again, paste the shared secret again.

> **Note:** Some of the music player is not verified yet. No call has reached a live Last.fm account. Music has been measured only while it played an AAC song, with a transition that only removed silence. The lossless and Dolby Atmos badges and the AutoMix animation rely on values that Music has not been seen to send. Drags, double-clicks and right-clicks in the island, the artwork click and the keyboard shortcuts have run only through Debug commands, or not at all.

## Permissions

macOS asks for each permission the first time a feature needs it, never at launch.

| Permission | When macOS asks | Used for |
| --- | --- | --- |
| System & App Protection Override, called Accessibility before macOS 27.3 | Never on macOS 27.3 and later. See [Let Mentra control your Mac](#let-mentra-control-your-mac) | Replacing the volume and brightness HUD, typing your password at the lock screen, and pasting a copy with a click |
| Camera | When you click **Allow…** under **Settings > Face Unlock** | Recognizing your face |
| System audio recording | When you turn on **Equalizer** under **Settings > Equalizer** | Processing the playing app's sound |
| Bluetooth | The first time a Bluetooth audio device becomes the sound output | AirPods battery levels |
| Location | When you turn on **Use Precise Location** under **Settings > Weather** | Weather for your exact position |
| Calendars | When you click **Allow…** on the Calendar page or under **Settings > Calendar** | Showing your events and adding the ones you type |
| Reminders | When you turn on **Show Reminders** under **Settings > Calendar** | Showing the reminders due each day and completing them |
| Automation | The first time you open the player while Music or Spotify plays | Favorite in Music, and shuffle and repeat in Spotify |
| Media & Apple Music | When you click **Allow…** under **Settings > Music** | Finding animated artwork through MusicKit |
| Paste from Other Apps | Never. macOS allows it until you turn it off in System Settings | Keeping what you copy on the Clipboard page |

Under **Settings**, each permission that a page uses has a row that says **Allowed** or **Not Allowed**. **Allow…** lets macOS ask. macOS asks only once, so after a refusal the button opens the right page of System Settings, and the row says what to choose there. Bluetooth and Automation have no row. Find them in System Settings under **Privacy & Security**.

### Let Mentra control your Mac

The volume and brightness keys, pasting with a click and Face Unlock share one permission. macOS 27.3 and later calls it **System & App Protection Override** and shows no dialog for it. You give it in System Settings:

1. Click **Allow…** beside **System & App Protection Override** under **Settings > Overlays**, **Settings > Face Unlock** or **Settings > Clipboard**. System Settings opens on the right page.
2. Click **+** and choose **Mentra** under **Recently Requested**. Mentra leaves that list after 8 minutes. To bring it back, click **Allow…** again.
3. Click **Override System Protections**, confirm each item, and enter your password.

macOS warns that an app with this permission can read and control everything on your Mac. Mentra uses it to catch the volume and brightness keys, to press Command-V, and to type your password at the lock screen.

**Choose Apps** is not enough. With it, macOS keeps the volume and brightness keys from Mentra and drops the keys that Mentra presses. If you chose it, select Mentra in the list, click **−**, and start again.

Before macOS 27.3, **Allow…** opens a dialog of macOS that leads to **Accessibility** in System Settings.

### Keep permissions after an update

Permissions carry over from build to build while the signing certificate stays the same. After a change of certificate, an earlier Accessibility grant stops matching even though System Settings still lists Mentra. To grant it again, run this command, then relaunch Mentra and click **Allow…** again:

```bash
tccutil reset Accessibility app.mentra.Mentra
```

## Privacy

Mentra contacts these services:

| Service | When | What it receives |
| --- | --- | --- |
| `api.github.com` | Mentra starts, every six hours after that, and each time you open Settings | The request for the latest version of Mentra |
| `github.com`, which sends the download on to `release-assets.githubusercontent.com` | You click **Update** under **Settings > About** | The request for the disk image of the new version |
| `api.open-meteo.com` | The weather page is on | Your coordinates, rounded to about 1 km |
| `ipapi.co` | The weather page is on, **Use Precise Location** is off, and no city is chosen | Your IP address, to estimate your city |
| `geocoding-api.open-meteo.com` | You search for a city | The name you type |
| `lrclib.net` | **Show Lyrics** is on | The title, artist, album and length of the song |
| `api.music.apple.com` | **Animated Artwork** is on and MusicKit or a developer token works | The title and artist of the song |
| `ws.audioscrobbler.com` | You connect a Last.fm account, and then while a song from the apps chosen in **Scrobble From** plays | The title, artist, album and length of each song, and when it started playing. Every call carries your API key, your session key once you are connected, and a signature made with your shared secret. |
| `www.last.fm` | You click **Connect…** under **Settings > Music > Last.fm** | Your API key and a token, in the approval page that your browser opens |

Mentra writes these files:

- `~/.claude/settings.json`, only when you turn on **Claude Code** under **Settings > Agents**. Before the first change, Mentra saves the original as `settings.json.mentra-backup`. Turning the setting off removes exactly Mentra's entries.
- `~/Library/Application Support/Mentra/agent/`, which holds the hook script and the events it hands to Mentra.
- `weather.json` in Mentra's cache folder, so the last forecast shows at once after a restart.
- Two items in your login keychain under the service `app.mentra.faceunlock`: your login password and the measurements of your face. **Forget Face and Password…** under **Settings > Face Unlock** deletes both.
- An item in your login keychain under the service `app.mentra.Mentra.lastfm`, with your Last.fm user name, session key and shared secret. **Disconnect** under **Settings > Music > Last.fm** deletes it.
- `~/Library/Application Support/Mentra/clipboard/`, once you turn on **Keep What You Copy** under **Settings > Clipboard**. It holds your copies, encrypted, in a file for each. The key is an item in your login keychain under the service `app.mentra.Mentra.clipboard`. **Delete All Copies…** in the same pane deletes the files and the key.

Mentra reads your events and reminders on your Mac and sends them nowhere. An event you add goes to the calendar you chose, and macOS syncs it as it does for the Calendar app. Mentra reads the clipboard only while **Keep What You Copy** is on, and sends your copies nowhere. Of a file you copy, it keeps the address and never opens the file. Face images, face measurements and your password never leave your Mac. The equalizer processes sound live and never records it.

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
| `Tools/NowPlayingProbe` | A silent fake music player. It publishes a track to the system, so you can test Now Playing without audio, and prints every command it receives. Its options are `--artwork` for a cover, `--queue` for five queued songs, `--format lossless\|hires\|atmos` for an audio format, `--transition` for an AutoMix transition, and `--elapsed SECONDS` for where the song starts. With `--queue`, `--format` or `--transition`, the song shows no artwork. |
| `Tools/make-icon.swift` | Redraws the app icon and the menu bar icon into the asset catalog. |
| `Tools/check-branch-name.sh <branch>` | Fails unless a branch is `main` or `<type>/<what-it-changes>`, such as `feat/shelf-airdrop`, with the type `feat`, `fix`, `chore` or `epic`. It also rejects the random name a Claude Code session starts with. The pre-push hook in `.githooks` and the **Branch name** check on pull requests run it. To turn on the hook, run `git config core.hooksPath .githooks` once per clone. |
| `Tools/test-typed-events.sh` | Tests how the Calendar page reads typed events in Portuguese, English and Spanish. Run it after a change in `Mentra/Features/Calendar/TypedEvents`. |
| `Tools/test-clipboard.sh` | Tests what the clipboard history records, skips, forgets and saves. It works on pasteboards, folders and a key of its own, and never touches your clipboard or your keychain. Run it after a change in `Mentra/Features/Clipboard`. |
| `Tools/test-permissions.sh` | Tests what a click on **Allow…** does and when a row changes, with a pretended macOS. Run it after a change in `Mentra/Core/Permissions`. |
| `Tools/test-agents.sh` | Tests the names on the Agents page, with Mentra's own hook script and a pretended Claude Code. Run it after a change in `Mentra/Features/Agent`. |
| `Tools/test-check-branch-name.sh` | Tests `Tools/check-branch-name.sh` on the branches of past pull requests and on names it must accept. The **Branch name** check runs it first. |
| `Tools/check-new-code.py [BASE [COMMIT]]` | Fails when a change adds a comment to the code, a word to an old comment, a SwiftUI animation that never ends, or a macOS permission handled outside `Mentra/Core/Permissions`. It compares the files on disk with the point where the branch left `origin/main`, or `COMMIT` with `BASE`. `Tools/build.sh`, the pre-push hook in `.githooks` and the **New code** check on pull requests run it. It needs Python 3, which comes with Xcode. |
| `Tools/test-check-new-code.sh` | Tests `Tools/check-new-code.py` on past commits and on small changes. The **New code** check runs it first. |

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

Mentra's own updater downloads the asset `Mentra-<version>.dmg` of the latest release. It installs the app inside only when that app meets the designated requirement of the running one. Keep the name of the asset, and sign every release with the same team and bundle ID. Otherwise the copies already installed cannot update themselves.

The cask in [httpepo/homebrew-tap](https://github.com/httpepo/homebrew-tap) follows the new release within six hours. To update it at once, run `gh workflow run update-casks.yml --repo httpepo/homebrew-tap`.

## License

Mentra is free software under the [GNU General Public License v3.0](LICENSE). You can use, study, share and change it. A changed version that you distribute must stay under the same license and come with its source code. The SFace face recognition model keeps its own license, Apache 2.0, as [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) describes.
