# Island presentation and pages

The island is the black shape over the notch. It matches the notch when nothing is happening, grows for an overlay or a live activity, and opens into pages (Now Playing, Weather, Agents) when the user hovers over it or clicks it. While it is open, a new overlay shows as a small badge in its header instead of closing it.

## Sub-features

- `island-window` places one panel at the top center of the chosen display, above the menu bar.
- `island-idle` draws a notch-sized shape when nothing is showing.
- `island-open` opens on hover after a short delay, or on click with Expand on Hover off, and closes when the pointer leaves or on a second click.
- `island-pages` shows Now Playing, plus Weather while the weather page is on, plus Agents while a session is listed, plus Shelf while it holds files, with the page title and one dot per page in the header.
- `island-page-fallback` shows Now Playing when the selected page is not available.
- `island-badge` shows an overlay as a header badge while the island is open.

## How to get to it (user POV)

- Move the pointer onto the notch and keep it there for a quarter second (Expand on Hover, on by default). Move it away to close.
- Click the notch with Expand on Hover off. Click again, or click anywhere else, to close.
- Swipe sideways with two fingers on the open island to change page, or click a page dot.
- Right-click the island for **Settings…** and **Quit Mentra**.

## Driving it with mentra-verify

Preconditions:

- A run launched with `mentra-verify launch`, and `mentra-verify doctor` exits 0.
- `mentra-verify expect idle 45` succeeds.

- **Window placement.** Run `mentra-verify windows island-window`. One line reads `role=island onscreen=1 display=builtin` with `y=0`, centered on that display: on a 1512-point-wide display, `x=410 y=0 w=692 h=264`.
- **Closed island.** Run `mentra-verify state island-idle` and `mentra-verify snapshot island-idle`. The state reads `presentation=idle expanded=false`, and the render shows only a notch-sized black shape at the top.
- **Hover to open (debug stand-in).** Run `mentra-verify cmd "hover on"`, then `mentra-verify expect expanded.nowPlaying 3`. The state reads `expanded=true hovering=true`. Run `mentra-verify cmd "hover off"`, then `mentra-verify expect idle 3`.
- **Open a page (debug stand-in).** Run `mentra-verify cmd expand`, `mentra-verify cmd "page weather"`, `mentra-verify expect expanded.weather 5` and `mentra-verify snapshot island-weather`. The header reads `Weather` on the left, with two dots on the right and the second one lit.
- **Unavailable page.** With no agent session listed, run `mentra-verify cmd "page agent"` and `mentra-verify state island-page-fallback`. The state reads `presentation=expanded.nowPlaying`.
- **Badge while open.** With the island open, run `mentra-verify cmd "post volume"`, `mentra-verify state island-badge` and `mentra-verify snapshot island-badge`. The state stays `expanded.<page>`, and the header shows a speaker symbol and a level bar where the page title was.
- **Close.** Run `mentra-verify cmd collapse`, then `mentra-verify expect idle 5`.

## Gotchas

- `hover`, `expand`, `collapse` and `page` set the same island state that the pointer does, but they skip the window's hit-testing, the click-outside handler and the two-finger swipe tracker. Report `island-open` and `island-pages` as proven through the debug stand-in. Real hover, clicks and swipes need a person or an Accessibility-enabled driver.
- With `--seed island.expandOnHover -bool false`, `hover on` only enlarges the closed island slightly (`hovering=true expanded=false`).
- A real pointer over the notch during a run hovers both the copy and the user's own Mentra, and a real click anywhere outside the open island closes it. Repeat a step whose state shows a change no command made.
- With `--seed island.hideInFullscreen -bool true` and a full-screen app on that display, the window is ordered out: `windows` shows `onscreen=0`, while `state` and `snapshot` still work. Without the seed, it stays on screen.
- With the lid closed, the island goes to the first display instead, so `windows` shows `display=external-<id>`.
