# Island presentation and pages

The island is the black shape over the notch. It matches the notch when nothing is happening, grows for an overlay or a live activity, and opens into pages (Now Playing, Calendar, Weather, Agents, Shelf, Clipboard) when the user hovers over it or clicks it. While it is open, a new overlay shows as a small badge in its header instead of closing it.

## Sub-features

- `island-window` places one panel at the top center of the chosen display, above the menu bar.
- `island-spaces` stays at the notch while the user moves between desktops and apps in full screen, and while Mission Control opens and closes.
- `island-idle` draws a notch-sized shape when nothing is showing.
- `island-edge` ends sharply: no shadow or other shade around the black shape, at any size.
- `island-motion` keeps everything inside the black shape while the island grows, shrinks or changes page, and the old content fades out as the new one fades in.
- `island-open` opens on hover after a short delay, or on click with Expand on Hover off, and closes when the pointer leaves or on a second click.
- `island-pages` shows Now Playing, plus Calendar while the calendar page is on, plus Weather while the weather page is on, plus Agents while a session is listed, plus Shelf while it holds files, plus Clipboard while the history is on and not empty, with the page title and one dot per page in the header.
- `island-page-fallback` shows Now Playing when the selected page is not available.
- `island-badge` shows an overlay as a header badge while the island is open.
- `island-help-tags` shows a help tag, such as **Output**, when the pointer rests on a button, a page dot, the artwork or a shelf file for about a second and a half.

## How to get to it (user POV)

- Move the pointer onto the notch and keep it there for a quarter second (Expand on Hover, on by default). Move it away to close.
- Click the notch with Expand on Hover off. Click again, or click anywhere else, to close.
- Swipe sideways with two fingers on the open island to change page, or click a page dot.
- Swipe sideways with three fingers, or press Control with an arrow key, to move to another desktop or app in full screen. Swipe up with three fingers for Mission Control.
- Right-click the island for **Settings…** and **Quit Mentra**.

## Driving it with mentra-verify

Preconditions:

- A run launched with `mentra-verify launch`, and `mentra-verify doctor` exits 0.
- `mentra-verify expect idle 45` succeeds.

- **Window placement.** Run `mentra-verify windows island-window`. One line reads `role=island onscreen=1 display=builtin` with `y=0` and `hidden=1`, centered on that display: on a 1512-point-wide display, `x=410 y=0 w=692 h=264`. Its level above the menu bar shows only in a copy launched with `--visible`, as `hidden=0`.
- **Another desktop (where the window belongs).** Run `mentra-verify windows island-spaces`. The `role=island` line reads `desktops=0`, so no desktop takes the island along. On code that keeps the island on every desktop, it reads their number.
- **Closed island.** Run `mentra-verify state island-idle` and `mentra-verify snapshot island-idle`. The state reads `presentation=idle expanded=false`, and the render shows only a notch-sized black shape at the top.
- **Edge at rest.** Run `mentra-verify shot island-edge-idle`. It prints `island=194x24` on a display without a notch, or about `191x32` on a MacBook Pro's own, then `CLEAN`. Run `mentra-verify cmd "post airPods"`, wait 0.8 s for the island to settle, and run `mentra-verify shot island-edge-card`: `island=414x116` or `418x124`, and `CLEAN`. A shadow prints `HALO`.
- **Motion (debug stand-in for the pointer, real pixels).** After `mentra-verify expect idle 10`, run `mentra-verify film island-motion-open expand`, then `mentra-verify film island-motion-close collapse`. Do the same with `"post airPods"` and `dismiss`, and with `"drag shelf"` and `"drag end"`. Each prints how the size changed, such as `island=194x24->578x196`, and `CLEAN`. In the sheets, the content sits inside the black shape in every frame.
- **Hover to open (debug stand-in).** Run `mentra-verify cmd "hover on"`, then `mentra-verify expect expanded.nowPlaying 3`. The state reads `expanded=true hovering=true`. Run `mentra-verify cmd "hover off"`, then `mentra-verify expect idle 3`.
- **Open a page (debug stand-in).** Run `mentra-verify cmd expand`, `mentra-verify cmd "page weather"`, `mentra-verify expect expanded.weather 5` and `mentra-verify snapshot island-weather`. The header reads `Weather` on the left, with three dots on the right and the third one lit.
- **Unavailable page.** With no agent session listed, run `mentra-verify cmd "page agent"` and `mentra-verify state island-page-fallback`. The state reads `presentation=expanded.nowPlaying`.
- **Badge while open.** With the island open, run `mentra-verify cmd "post volume"`, `mentra-verify state island-badge` and `mentra-verify snapshot island-badge`. The state stays `expanded.<page>`, and the header shows a speaker symbol and a level bar where the page title was.
- **Close.** Run `mentra-verify cmd collapse`, then `mentra-verify expect idle 5`.

## Gotchas

- `hover`, `expand`, `collapse` and `page` set the same island state that the pointer does, but they skip the window's hit-testing, the click-outside handler and the two-finger swipe tracker. Report `island-open` and `island-pages` as proven through the debug stand-in. Real hover, clicks and swipes need a person or an Accessibility-enabled driver.
- With `--seed island.expandOnHover -bool false`, `hover on` only enlarges the closed island slightly (`hovering=true expanded=false`).
- A hidden copy ignores the real pointer and clicks. With `--visible`, a real pointer over the notch hovers both the copy and the user's own Mentra, and a real click anywhere outside the open island closes it. Repeat a step whose state shows a change no command made.
- `film` compares each frame with the island's own solid shape, so `CLEAN` says nothing about how the animation looks. Open the sheet.
- `film` needs a command that changes the island. `expand` on an open island, or `page agent` on the Agents page, prints `STILL`, also while the bars or the clock move.
- With `--seed island.hideInFullscreen -bool true` and a full-screen app on that display, the window is ordered out: `windows` shows `onscreen=0`, while `state` and `snapshot` still work. Without the seed, it stays on screen.
- A help tag needs a real pointer that rests in a window that takes the mouse, so `island-help-tags` needs a person and a copy launched with `--visible`. AppKit shows no second tag until the pointer has moved.
- `desktops=0` says where the window belongs, not what the user sees during a move. Only a film of the display while the Space changes shows that, and it takes over the user's screen for about 15 seconds.
- A hidden copy does not rise with Mission Control, because it would come out from behind the desktop picture. Test that with `--visible`, over an app in full screen.
- With the lid closed, the island goes to the first display instead, so `windows` shows `display=external-<id>`.
