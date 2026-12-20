# Now Playing

While any app plays, the closed island shows the song's artwork on the left and a level meter on the right. The open island's Now Playing page shows the artwork, title and artist, the elapsed and remaining time on a progress bar, and the playback controls. When the app shares its queue, a queue button puts the songs after the current one in place of the title and progress. An **Up Next** card previews the next song 10 s before the handover. Mentra reads the system Now Playing, the queue included, through its perl-hosted MentraBridge helper, so the fake probe track exercises the same path as a real player.

## Sub-features

- `np-activity` shows the compact music island while something plays.
- `np-page` shows the title, artist, artwork, elapsed and remaining time, and a pause button while playing.
- `np-color` tints the meter and the progress bar with the artwork's color.
- `np-collapse` ends the music island a set time after playback stops (**Collapse on Pause**, 30 s by default).
- `np-controls` covers previous, play or pause, next, seeking, the left button (shuffle, repeat or favorite) and the output device menu.
- `np-left-menu` is the left button's right-click menu: **Shuffle**, **Repeat Off**, **Repeat All** and **Repeat One** (**Repeat Off** and **Repeat On** for Spotify), **Favorite** for Music, and the **Left Button** choice. For any other app it holds only the choice.
- `np-artwork-click` opens the app that plays the song when its artwork is clicked, or the **Default Music App** when the app is unknown. The empty page, **Nothing Playing**, has an **Open Music** or **Open Spotify** button for the default app while that app is installed.
- `np-queue` puts the songs after the current one, at most 12 from the bridge, in place of the title and progress while the queue button is on. The button shows a list symbol, and its help tag reads **Queue**. A double-click plays a song, a drag moves it, and the remove button that a row shows under the pointer removes it, as far as the app allows. A row's right-click menu has **Play Now**, **Play Next** and **Remove from Queue**. Without songs, the page says **The Queue Is Empty**, **No Queue** or **Spotify Isn't Connected**, the last with an **Open Settings** button.
- `np-spotify-queue` reads Spotify's queue through the Web API once an account is connected under **Settings > Music > Spotify Queue**, and plays a queued song by skipping forward to it.
- `np-upnext` shows the first song in Up Next in a card with a countdown ring, from 10 s before the handover until the handover. The handover is the start of the song's transition into the next one when the app reports one, as Music does for AutoMix, or else the end of the song.
- `np-quality` ends the artist line with a **Lossless**, **Hi-Res Lossless** or **Dolby Atmos** badge.
- `np-automix` marks an audible transition into the next song: an **AutoMix** badge, a ring around the artwork, the next song's artwork sweeping in, a lighter stretch on the progress bar, and level bars that ripple on the compact island.
- `np-shortcuts` takes keyboard focus while the open island shows the player, and runs the player's shortcuts: Space, Command with the arrow keys, and Esc.
- `np-lastfm` sends each song to Last.fm as it starts, and scrobbles it after half its length or 4 minutes.
- `np-lyrics` and `np-motion-artwork` cover synced lyrics and Apple Music motion artwork.

## How to get to it (user POV)

- Play anything in Music, Spotify or a browser.
- Hover over the notch while music plays to open the Now Playing page.
- Swipe sideways on the compact music island to skip tracks.
- Click the queue button beside the output menu to show the queue, and click it again or press Esc to go back to the song. In the queue, double-click a song, drag it, point at it and click its remove button, or right-click it.
- Let a song with another song after it in the queue play into its last 10 s for the **Up Next** card.
- Play a lossless or Dolby Atmos song in Music for the badge, or let AutoMix in Music mix into the next song for the animation.
- While the open island shows the player, press Space, Command with an arrow key, or Esc.
- Click the artwork, or the **Open Music** button on **Nothing Playing**. Right-click the left button.
- Under **Settings > Music**, choose when the island collapses after a pause, the left button, the **Default Music App**, the keyboard shortcuts, song colors, lyrics and motion artwork, and connect **Spotify Queue** and **Last.fm**. Under **Settings > Overlays**, switch **Up Next** off or show it during Focus.

## Driving it with mentra-verify

Preconditions:

- A run launched with `mentra-verify launch`. For a short collapse, add `--seed music.collapseOnPause -string instant`.
- `mentra-verify doctor` exits 0, and `mentra-verify expect idle 45` succeeds, so no other media holds Now Playing.
- For the Up Next timer, a launch in which the probe's song has not had its card yet (see Gotchas), and `focus=false` in `mentra-verify state` or `--seed overlay.upNext.duringFocus -bool true` at launch.

- **Publish a track (real path).** Run `mentra-verify probe 40 --artwork`, then `mentra-verify expect activity.nowPlaying 8` and `mentra-verify snapshot np-activity`. The probe prints its pid and the track name. The render shows an orange-to-magenta square on the left of the compact island and pink-red meter bars on the right.
- **Open the page (debug stand-in for hover).** Run `mentra-verify cmd expand`, `mentra-verify cmd "page nowPlaying"`, `mentra-verify expect expanded.nowPlaying 5` and `mentra-verify snapshot np-page`. The header reads `Now Playing`. The page shows `Mentra Probe Song`, `Probe Artist`, the gradient artwork, an elapsed time from `0:12` upward and a negative remaining time of a 3:20 track, a pink-red progress bar, and a pause button.
- **Track goes away.** Run `mentra-verify cmd collapse` and wait for the probe to exit at the end of its 40 s. Then run `mentra-verify expect idle 45` (about 5 s with `music.collapseOnPause` set to `instant`).
- **Controls.** Not drivable without clicks. When a person clicks a control during a run, the probe logs it to `logs/probe.log`, such as `command togglePlayPause` or `seek to 95.0`, which proves the command reached the player.
- **Read the queue (real path).** Run `mentra-verify probe 60 --queue`, `mentra-verify expect activity.nowPlaying 8` and `mentra-verify state np-queue-read`. The state reads `track="Mentra Probe Song" queue=5 abilities=play,remove,reorder quality=none transition=none inTransition=false`.
- **Show the queue (debug stand-in for the queue button).** Run `mentra-verify cmd expand`, `mentra-verify cmd "page nowPlaying"` and `mentra-verify expect expanded.nowPlaying 5`, then `mentra-verify cmd "queueview on"`, `mentra-verify state np-queue-open` and `mentra-verify snapshot np-queue-open`. The state reads `queueView=true`. Right of the gray artwork with a music note, the render lists `Queued Song 1` to `Queued Song 4` by `Queue Artist 1` to `Queue Artist 4`, at `2:40`, `2:50`, `3:00` and `3:10`, over the faded top of a fifth row. The queue button beside the output menu is lit.
- **Move, remove and play a song (debug stand-in for a drag, the remove button and a double-click).** With the queue showing, run `mentra-verify cmd "queue move 4 1"` and `mentra-verify snapshot np-queue-moved`, then `mentra-verify cmd "queue remove 2"` and `mentra-verify snapshot np-queue-removed`. Each command makes the call that a click makes, and reaches the probe through MediaRemote, which is the real command path. `logs/probe.log` gains `command reorderQueue contentItemID=probe-4 insertAfterContextItemID=probe-0`, then `command removeFromPlaybackQueue contentItemID=probe-1`. The renders list songs 4, 1, 2 and 3 over a faded fifth row, then songs 4, 2, 3 and 5. Then run `mentra-verify cmd "queue play 2"` and `mentra-verify state np-queue-played`. The probe logs `command playItemInQueue contentItemID=probe-2` and plays that song, and the state reads `track="Queued Song 2" queue=2`.
- **Leave the queue (debug stand-in for Esc).** With the queue showing, run `mentra-verify cmd "key close"` and `mentra-verify state np-queue-esc`. The state still reads `presentation=expanded.nowPlaying`, now with `queueView=false`. A second `mentra-verify cmd "key close"` closes the island, so `mentra-verify expect activity.nowPlaying 5` succeeds.
- **Key focus (real window state) and a shortcut (debug stand-in for its key).** Launch with `--seed music.shortcutsEnabled -bool true`, since `launch` turns the shortcuts off. With the probe playing and the island closed, `mentra-verify state np-keys-closed` reads `keyFocus=false`. Run `mentra-verify cmd expand`, `mentra-verify cmd "page nowPlaying"`, `mentra-verify expect expanded.nowPlaying 5` and `mentra-verify state np-keys-open`, which reads `keyFocus=true`. The island's key sink is now the key window, and Mentra stays in the background. Run `mentra-verify cmd "key nextTrack"`, and `logs/probe.log` gains `command nextTrack`. Run `mentra-verify cmd "key close"`, then `mentra-verify expect activity.nowPlaying 5`, which reads `keyFocus=false`.
- **Up Next card (real path for the timer).** Run `mentra-verify probe 30 --queue --elapsed 186`, `mentra-verify expect activity.nowPlaying 8`, then `mentra-verify expect overlay.upNext 10` and `mentra-verify snapshot np-upnext`. The card comes when the song reaches 190 s, 10 s before its end at 200 s. The render shows `Up Next`, `Queued Song 1` and `Queue Artist 1` beside the gray artwork, and a ring around the seconds left. At the handover, about 10 s after the card came, `mentra-verify expect activity.nowPlaying 12` succeeds.
- **Up Next card (debug stand-in for the timer).** With the probe's queue showing, `mentra-verify cmd upnext` posts the card for the first song in Up Next at once, and the card leaves 10 s later. Without a probe, `mentra-verify cmd "post upNext"` shows a sample card for `Sample Song` by `Sample Artist`.
- **Quality and AutoMix (real path through the bridge).** Run `mentra-verify probe 30 --format hires --transition --elapsed 192`, `mentra-verify expect activity.nowPlaying 8`, `mentra-verify state np-automix` and `mentra-verify snapshot np-automix-compact`. The state reads `quality=Hi-Res Lossless transition=190.0-198.0/1 inTransition=true`. In the render, the six level bars mirror each other about the middle, which is the ripple. Bouncing bars show no such symmetry. Then run `mentra-verify cmd expand`, `mentra-verify cmd "page nowPlaying"`, `mentra-verify expect expanded.nowPlaying 5` and `mentra-verify snapshot np-automix-open`. The artist line ends in an `AutoMix` badge with a merge symbol and a `Hi-Res Lossless` badge, and a white ring surrounds the artwork. `--format lossless` gives `Lossless`, and `--format atmos` gives `Dolby Atmos`.
- **Quality and AutoMix on any song (debug stand-in).** `mentra-verify cmd "quality hires"` sets the badge of the song that shows, and `lossless`, `atmos` and `none` work the same way. `mentra-verify cmd "transition on"` makes the song report an audible transition from 5 s before its position to 5 s after it, and `mentra-verify cmd "transition off"` removes it. Both hold until the song changes.
- **Nothing Playing.** With nothing playing, run `mentra-verify cmd expand`, `mentra-verify cmd "page nowPlaying"`, `mentra-verify expect expanded.nowPlaying 5` and `mentra-verify snapshot np-idle`. The render shows `Nothing Playing` and an `Open Music` button, which shows while Music, the default app, is installed. Clicking it needs a person, and it would bring Music to the front.
- **Artwork click, the left button's menu, the queue under a pointer, and real keys.** Not drivable: they need a pointer or a keyboard. The artwork click would also bring an app to the front, and the left button's menu runs AppleScript, for which the copy has no Automation access.
- **Last.fm and the Spotify queue.** Not verifiable with this skill. Both need the user's own credentials and an approval in the browser.

## Gotchas

- The probe replaces the Mac's Now Playing while it runs: the user's own Mentra shows `Mentra Probe Song` too, and the media keys go to the probe. Keep it short; `stop` ends it.
- Media the user starts later takes Now Playing back, and the state then shows their music.
- `snapshot` draws the output device menu as a yellow box with a 🚫 sign: `ImageRenderer` cannot draw that AppKit-backed control. Use `windows` to confirm the real window, or `shot` with the user's consent for its pixels.
- With **Show Lyrics** on (the default), Mentra asks `lrclib.net` for the probe's lyrics and finds none.
- Motion artwork needs MusicKit for the App ID `app.mentra.Mentra`. The copy runs as `app.mentra.Mentra.verify`, so `np-motion-artwork` cannot be verified with it.
- One probe runs at a time, and `probe` refuses while the last one is up. Let it exit at the end of its seconds before the next recipe's `probe`.
- `queue` acts only on the probe's queue, whose items are named `probe-…`. While another player's queue shows, Mentra logs `queue acts only on NowPlayingProbe's queue` (see `mentra-verify logs`) and sends nothing.
- `key playPause`, `key nextTrack` and `key previousTrack` act only while the song the island shows comes from NowPlayingProbe, and log a refusal otherwise, so they never reach the user's player. `key volumeUp` and `key volumeDown` move the system volume one step, as the keys do, so send the opposite action afterwards. `key` runs the action whether or not the island has keyboard focus.
- `key volumeUp` and `key volumeDown` move the Mac's real output volume one step, and `stop` does not put it back. Read the volume first with `osascript -e 'output volume of (get volume settings)'`, and set it back with `osascript -e 'set volume output volume N'`.
- With `--seed music.shortcutsEnabled -bool true`, the open player holds keyboard focus (`keyFocus=true`), so the keys the user types go to the copy's island until it closes. Collapse right after each step on the page.
- With `--queue`, `--format` or `--transition`, the probe publishes its songs through a playback queue, which carries no artwork. `--artwork` then shows nothing, every song has the gray music-note artwork, and no next artwork sweeps in for `np-automix`.
- Mentra remembers only the last song it showed an Up Next card for, and the probe's song is the same song in every run. After its card, a later probe run in the same launch shows no card, unless another song had one in between. `stop` and `launch` again before the timer recipe.
- The card follows the overlay settings: a Focus mode hides it by default, and `overlay.upNext.enabled` turns it off. `post` and `upnext` skip both.
- `queueview on` works only after `expand`, because each opening of the island starts on the song.
- The `transition` and `quality` edits last until another song shows, as after `queue play` or when the probe exits.
