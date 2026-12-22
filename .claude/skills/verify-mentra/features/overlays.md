# Overlays

Overlays are short events that grow the island for a moment: volume, brightness, battery, AirPods and Focus. A newer overlay replaces the one showing, and each one closes on its own (volume and brightness after 1.6 s, battery and Focus after 2.6 s, AirPods after 4 s), returning the island to what it showed before. The Up Next card is an overlay too, and [now-playing.md](./now-playing.md) covers it.

## Sub-features

- `overlay-volume`, `overlay-brightness`, `overlay-power`, `overlay-airpods` and `overlay-focus` each draw their kind of event: AirPods in the medium size, the others in the HUD size.
- `overlay-timeout` closes the overlay after its duration.
- `overlay-replace` lets a newer overlay take the place of the current one.
- `overlay-real-volume` shows the new level whenever the system output volume changes, which is how Mentra works without Accessibility access.
- `overlay-settings` hides kinds the user switched off under **Settings > Overlays**, and kinds hidden while a Focus mode is on.

## How to get to it (user POV)

- Press the volume or brightness keys, or change the volume from the menu bar or another app.
- Plug in or unplug the charger, or let the battery run low.
- Connect AirPods.
- Turn a Focus mode on or off.
- Under **Settings > Overlays**, switch a kind off or hide it during Focus.

## Driving it with mentra-verify

Preconditions:

- A run launched with `mentra-verify launch`, and `mentra-verify doctor` exits 0.
- `mentra-verify expect idle 45` succeeds.
- For `overlay-real-volume`, the current output has a settable volume (built-in speakers or AirPods; not most HDMI outputs).

- **Each kind (debug stand-in).** For each KIND in `volume`, `brightness`, `power`, `airPods` and `focus`, run `mentra-verify cmd "post KIND"`, `mentra-verify state overlay-KIND` and `mentra-verify snapshot overlay-KIND`. The state reads `presentation=overlay.KIND`. The samples render as follows: volume, a speaker, a level bar and `60`; brightness, a sun, a level bar and `75`; battery, a green battery with a bolt and `82%` over `Charging`; AirPods, a taller island with `AirPods Pro` over `Connected` and rings for `92` (L), `88` (R) and `64` (Case); Focus, a purple moon and `Do Not Disturb`.
- **Timeout.** Run `mentra-verify cmd "post volume"`, then `mentra-verify expect idle 5`. It succeeds about 1.6 s after the post, or returns to the live activity the island showed before.
- **Replace.** Run `mentra-verify cmd "post volume"`, `mentra-verify cmd "post brightness"` and `mentra-verify state overlay-replace`. The state reads `presentation=overlay.brightness`.
- **Real volume change.** Run `mentra-verify volume bump`, then right away `mentra-verify state overlay-real-volume` and `mentra-verify snapshot overlay-real-volume`, then `mentra-verify volume restore`. The bump prints `output volume A -> B`, the state reads `presentation=overlay.volume`, and the render shows the speaker and the level `B`.
- **Kind switched off (real path).** Stop, then launch with `mentra-verify launch --seed overlay.volume.enabled -bool false`. Run `mentra-verify volume bump`, `mentra-verify state overlay-settings-off`, then `mentra-verify volume restore`. The state never shows `overlay.volume`. As a contrast, `mentra-verify cmd "post volume"` still shows it, because `post` ignores the setting.

## Gotchas

- `post` skips the user's overlay settings and the Focus rules. Only a real input with seeded preferences proves `overlay-settings`.
- Only the volume has a safe real input here. Brightness and media keys need Accessibility, and the charger, AirPods and Focus need a person. Report those kinds as proven through the debug stand-in.
- `volume bump` changes the user's real output volume by 3 points, and the user's own Mentra shows the change too. Always `mentra-verify volume restore`; `stop` also restores a bump left behind.
- Take the state right after the bump: the overlay is gone 1.6 s later.
- Switching the output device silences volume overlays for 1.5 s.
- When the state shows `focus=true`, real battery and AirPods overlays are hidden by default (`overlay.power.duringFocus` and `overlay.airPods.duringFocus` are false).
- The copy has no Accessibility access, so the HUD runs in passive mode: the volume keys keep the macOS HUD, and Mentra shows the change next to it.
