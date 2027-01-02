# Changelog

All notable changes to Mentra are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and Mentra follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.8.2] - 2027-01-02

### Fixed

- The Agents page shows the name that each Claude Code session has in Claude, and follows a new name within 10 seconds. It showed the session's folder, which has a random name such as `epic-mclaren-070985` when Claude works in a worktree. A session without a name shows the folder of its project.

## [1.8.1] - 2027-01-02

### Changed

- Every macOS permission looks and works the same under **Settings**. A row says **Allowed** or **Not Allowed**, and follows a change in System Settings when you return to Mentra. **Allow…** lets macOS ask. When macOS does not ask, the button opens the right page of System Settings, and the row says what to choose there.

### Fixed

- Mentra uses your location when you have allowed it. It missed the answer that macOS gives while Mentra starts. So **Settings > Weather** asked for a permission it already had, the button did nothing, and the weather page estimated your city from your IP address.
- The button that lets Mentra control the Mac works on macOS 27.3 and later, under **Settings > Overlays**, **Settings > Face Unlock** and **Settings > Clipboard**. macOS stopped showing its dialog for apps like Mentra, so **Grant Access…** did nothing. The button, now **Allow…**, opens **System & App Protection Override** in System Settings.
- Mentra counts this permission as given only when it may control the whole Mac. macOS 27.3 and later can also let an app control a few chosen apps. macOS then keeps the volume keys from Mentra and drops the keys that Mentra presses, and Mentra said **Granted** all the same.

## [1.8.0] - 2027-01-01

### Added

- A Clipboard page in the open island, with the text, links, images and files you copied. Click a copy to paste it where you are typing. Point at it to pin or remove it, drag it into a document, or right-click it for more. Pasting with a click uses the Accessibility access of the volume keys, and without that access the click puts the copy back on the clipboard. Mentra skips what password apps and private browser windows copy, and encrypts what it keeps. The page is off until you turn on **Keep What You Copy** under **Settings > Clipboard**, where you also choose how many copies to keep.

## [1.7.0] - 2026-12-31

### Changed

- The Settings window wears Mentra's own colors instead of blue and gray: burgundy on warm white in light mode, and burgundy on black in dark mode. A gradient rises from the bottom of the sidebar, and fills the bottom of **About**. Every setting is where it was.
- Values and explanations in Settings have more contrast, so they are easier to read. Links are underlined.

## [1.6.2] - 2026-12-27

### Fixed

- The island stays at the notch while you move between desktops and apps in full screen, with a three-finger swipe or with Control and an arrow key. Before, it vanished when the move began and slid back in with the next screen.
- The island stays at the notch, in front of everything, while Mission Control opens and closes. Before, an app in full screen covered it or shrank together with it.

## [1.6.1] - 2026-12-26

### Removed

- The comments in the app's source code, except two that warn about a trap. Mentra looks and works as in 1.6.0.

## [1.6.0] - 2026-12-26

### Added

- A repeat button beside the shuffle button on the music page, for Music and Spotify. In Music, each click goes from off to all songs to one song. **Left Buttons** under **Settings > Music** was **Left Button**. It now chooses shuffle and repeat, favorite and repeat, repeat alone, or none, and keeps the choice you made before.

### Changed

- Shuffle and repeat in Music no longer need the Automation permission. Favorites in Music and everything in Spotify still do.

### Fixed

- The shuffle button now shows whether shuffle is on. A button is lit in the song's color while its mode is on, and its help tag names the mode. Before, on and off differed only in how bright the symbol was. The buttons also follow a change you make in Music while the island is open.

## [1.5.0] - 2026-12-26

### Added

- A Calendar page in the open island, with the day on the left and the month on the right. It shows the events of the Calendar app, so accounts such as iCloud, Google and Exchange appear once they are set up on your Mac. Click a day to see it, or an event for its details. **Join** opens the Google Meet, Zoom, Teams, Webex or FaceTime link of an event. macOS asks for access only when you click **Allow Calendar Access…** on the page.
- The current event in the closed notch. A countdown starts 10 minutes before an event, and a ring shows how much of it is left while it runs. **Settings > Calendar** turns it off.
- New events from a sentence in English, Portuguese or Spanish. Click the plus button on the Calendar page and type `Lunch tomorrow at 1pm` or `Reunião segunda às 10h`. The page shows the title, date and time it understood before you add the event.
- Reminders beside the events, with a circle that completes them. Turn on **Show Reminders** under **Settings > Calendar**.

## [1.4.1] - 2026-12-26

### Changed

- The island no longer casts a dark shadow on the windows under it.
- The red outline for matching the island to your notch shows only while **Red Outline** under **Settings > General** is on, and it starts off. Before, opening Settings drew the outline, and closing the window left it on the island.

### Fixed

- The music page no longer shows outside the black island for a moment while the island opens or closes. The other pages, the AirPods card and the drop zones no longer do either. What the island showed before now fades out instead of vanishing.
- Mentra no longer keeps a CPU core about 10% busy while music plays or a Claude Code session runs. The moving bars and the session's mark look the same and now take 0.5% or less. The open music page takes less than half of what it did. The Now Playing card on the lock screen takes less too. The **Up Next** card and an AutoMix transition still take more for the few seconds they last.
- Moving the pointer elsewhere on the screen no longer costs Mentra about 5% of a core.
- Help tags now show when the pointer rests on the island's buttons, page dots, artwork and shelf files. They showed only while Mentra's own settings window was in front.
- With **Hide in Full Screen** on, the island opens again when you leave full screen with the pointer on the notch. While the island is hidden, Mentra no longer follows the pointer.

## [1.4.0] - 2026-12-24

### Added

- Updates inside Mentra. Mentra looks for a new version on GitHub when it starts, every six hours after that, and each time you open Settings. When there is one, the menu bar menu shows an item such as **Update to Mentra 1.5.0…**, which opens **Settings > About**. **Update** there downloads the new version and checks that the same developer signed it, and **Restart Now** installs it and opens Mentra again. This works after a Homebrew install too. Mentra 1.3.0 and earlier do not have it, so install this version with `brew upgrade --cask mentra` or from its disk image.

### Changed

- The menu bar icon is the m of Mentra's app icon. It was a capsule.

## [1.3.0] - 2026-12-23

### Changed

- The island stays visible over apps in full screen. To hide it there, turn on **Hide in Full Screen** under **Settings > General**. If you changed that setting before, Mentra keeps your choice.

### Fixed

- With **Hide in Full Screen** on, the island no longer appears over an app that is already in full screen when Mentra starts.

## [1.2.0] - 2026-12-22

### Added

- The playing app's queue on the music page. When the app shares its queue, as Music does, a queue button beside the output menu lists the songs after the current one. Double-click a song to play it, drag it to move it, or point at it and click its remove button. Right-click it for **Play Now**, **Play Next** and **Remove from Queue**.
- Last.fm scrobbling with the API key and shared secret of your own Last.fm API account, connected under **Settings > Music > Last.fm**. Mentra sends each song as it starts and scrobbles it after half its length or 4 minutes, from the apps chosen in **Scrobble From**.
- An **Up Next** card about 10 seconds before a song ends, or before AutoMix starts to mix it into the next one, with the next song and a countdown. **Settings > Overlays** turns it off, and it stays hidden during a Focus mode unless you tick **During Focus**.
- Badges for **Lossless**, **Hi-Res Lossless** and **Dolby Atmos** songs in Music, and an animation while AutoMix mixes one song into the next.
- Keyboard shortcuts while the open island shows the music page. Space plays or pauses, Command with the arrow keys skips songs and changes the volume, and Esc leaves the queue, then closes the island. The island takes keyboard focus without bringing Mentra to the front. **Settings > Music > Keyboard Shortcuts** changes each shortcut, or turns them all off.
- A click on the artwork that opens the app that plays the song. When Mentra can't tell which app that is, it opens the **Default Music App** chosen under **Settings > Music**, as does a new button on the empty music page.
- Every option of the playing app on a right-click of the left button: **Shuffle**, the repeat modes and **Favorite**, then the choice of button.

## [1.1.0] - 2026-12-20

### Added

- A shelf, and AirDrop from the notch. Drag files from Finder to the notch, and the island opens into two zones. Files dropped on **Shelf** stay on a new Shelf page of the open island, where you can open them, drag them out, show them in Finder, send them with AirDrop or remove them. Files dropped on **AirDrop** open the system AirDrop window. The shelf follows a file that you move or rename, and it empties when Mentra quits. **Accept Files Dragged to the Notch** under **Settings > Shelf** turns the zones off.

## [1.0.0] - 2026-12-18

### Added

- The island. Mentra draws over the notch of each screen you choose and opens when you hover over it, or when you click it with **Expand on Hover** off. On a display without a notch, it draws a small pill at the top center instead. Two-finger swipes on the open island change pages: music, weather and agents.
- Music from any app that plays: artwork, title, artist and a progress bar you can drag, with previous, play or pause, next, an output device menu, and a left button for shuffle, repeat or favorite in Music and Spotify. The island takes the color of the artwork and closes a set time after you pause. A sideways swipe on the small music island skips to the next or previous track.
- Synced lyrics from LRCLIB.
- Apple Music motion artwork, played muted and looped on the music page, through MusicKit or a developer token pasted under **Settings > Music**.
- Volume and brightness keys that show their level in the notch instead of the system HUD, with finer steps while you hold Option and Shift. Without Accessibility access, the notch shows volume changes next to the system HUD.
- Overlays for charger changes, low battery, the battery levels of AirPods when they connect, and Focus modes turning on or off. You can switch each overlay off, or hide it while a Focus mode is on. Optional sounds when the Mac locks and unlocks.
- A weather page from Open-Meteo with the current conditions, the next hours and a five-day layout, for your precise location, a city you choose, or the city of your IP address.
- Claude Code sessions in the island and in the Agents pane: what each session is doing, which one needs your approval, and its terminal brought forward when you click it. Turning on **Claude Code** under **Settings > Agents** saves `~/.claude/settings.json` as `settings.json.mentra-backup`, then adds Mentra's hook. Turning it off removes exactly Mentra's entries.
- An equalizer for each app: a six-band curve with presets and an automatic preamp, applied live to the sound of the app that plays through a Core Audio process tap, with a crossfade between curves and a peak limiter.
- A Now Playing card above the password field of the lock screen, with the song, its progress and the playback controls. The card never takes keyboard focus.
- Face Unlock. At the lock screen, **Unlock with Face** below the notch checks your face with the built-in camera and the SFace model, asks for a blink, and types your login password. The password and the measurements of your face stay in your login keychain. Face Unlock is off until you enroll your face, save your password and turn it on, and it works only for a set time after you lock, for at most three failed scans, and after you have unlocked once with your password since Mentra started.
- A menu bar icon and a settings window with a pane for each feature, **Launch at Login**, **Hide in Full Screen**, **Hide from Screen Capture** and **Keep Display Awake**.
- A disk image, `Mentra-1.0.0.dmg`, signed with a Developer ID and notarized by Apple, and a Homebrew cask in [httpepo/homebrew-tap](https://github.com/httpepo/homebrew-tap): `brew install --cask httpepo/tap/mentra`.
- The source code under the GNU General Public License v3.0.

[Unreleased]: https://github.com/httpepo/mentra/compare/v1.8.2...HEAD
[1.8.2]: https://github.com/httpepo/mentra/compare/v1.8.1...v1.8.2
[1.8.1]: https://github.com/httpepo/mentra/compare/v1.8.0...v1.8.1
[1.8.0]: https://github.com/httpepo/mentra/compare/v1.7.0...v1.8.0
[1.7.0]: https://github.com/httpepo/mentra/compare/v1.6.2...v1.7.0
[1.6.2]: https://github.com/httpepo/mentra/compare/v1.6.1...v1.6.2
[1.6.1]: https://github.com/httpepo/mentra/compare/v1.6.0...v1.6.1
[1.6.0]: https://github.com/httpepo/mentra/compare/v1.5.0...v1.6.0
[1.5.0]: https://github.com/httpepo/mentra/compare/v1.4.1...v1.5.0
[1.4.1]: https://github.com/httpepo/mentra/compare/v1.4.0...v1.4.1
[1.4.0]: https://github.com/httpepo/mentra/compare/v1.3.0...v1.4.0
[1.3.0]: https://github.com/httpepo/mentra/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/httpepo/mentra/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/httpepo/mentra/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/httpepo/mentra/releases/tag/v1.0.0
