# Now Playing

While any app plays, the closed island shows the song's artwork on the left and a level meter on the right. The open island's Now Playing page shows the artwork, title and artist, the elapsed and remaining time on a progress bar, and the playback controls. Mentra reads the system Now Playing through its perl-hosted MentraBridge helper, so the fake probe track exercises the same path as a real player.

## Sub-features

- `np-activity` shows the compact music island while something plays.
- `np-page` shows the title, artist, artwork, elapsed and remaining time, and a pause button while playing.
- `np-color` tints the meter and the progress bar with the artwork's color.
- `np-collapse` ends the music island a set time after playback stops (**Collapse on Pause**, 30 s by default).
- `np-controls` covers previous, play or pause, next, seeking, the left button (shuffle, repeat or favorite) and the output device menu.
- `np-lyrics` and `np-motion-artwork` cover synced lyrics and Apple Music motion artwork.

## How to get to it (user POV)

- Play anything in Music, Spotify or a browser.
- Hover over the notch while music plays to open the Now Playing page.
- Swipe sideways on the compact music island to skip tracks.
- Under **Settings > Music**, choose when the island collapses after a pause, the left button, song colors, lyrics and motion artwork.

## Driving it with mentra-verify

Preconditions:

- A run launched with `mentra-verify launch`. For a short collapse, add `--seed music.collapseOnPause -string instant`.
- `mentra-verify doctor` exits 0, and `mentra-verify expect idle 45` succeeds, so no other media holds Now Playing.

- **Publish a track (real path).** Run `mentra-verify probe 40 --artwork`, then `mentra-verify expect activity.nowPlaying 8` and `mentra-verify snapshot np-activity`. The probe prints its pid and the track name. The render shows an orange-to-magenta square on the left of the compact island and pink-red meter bars on the right.
- **Open the page (debug stand-in for hover).** Run `mentra-verify cmd expand`, `mentra-verify cmd "page nowPlaying"`, `mentra-verify expect expanded.nowPlaying 5` and `mentra-verify snapshot np-page`. The header reads `Now Playing`. The page shows `Mentra Probe Song`, `Probe Artist`, the gradient artwork, an elapsed time from `0:12` upward and a negative remaining time of a 3:20 track, a pink-red progress bar, and a pause button.
- **Track goes away.** Run `mentra-verify cmd collapse` and wait for the probe to exit at the end of its 40 s. Then run `mentra-verify expect idle 45` (about 5 s with `music.collapseOnPause` set to `instant`).
- **Controls.** Not drivable without clicks. When a person clicks a control during a run, the probe logs it to `logs/probe.log`, such as `command togglePlayPause` or `seek to 95.0`, which proves the command reached the player.

## Gotchas

- The probe replaces the Mac's Now Playing while it runs: the user's own Mentra shows `Mentra Probe Song` too, and the media keys go to the probe. Keep it short; `stop` ends it.
- Media the user starts later takes Now Playing back, and the state then shows their music.
- `snapshot` draws the output device menu as a yellow box with a 🚫 sign: `ImageRenderer` cannot draw that AppKit-backed control. Use `windows` to confirm the real window, or `shot` with the user's consent for its pixels.
- With **Show Lyrics** on (the default), Mentra asks `lrclib.net` for the probe's lyrics and finds none.
- Motion artwork needs MusicKit for the App ID `app.mentra.Mentra`. The copy runs as `app.mentra.Mentra.verify`, so `np-motion-artwork` cannot be verified with it.
