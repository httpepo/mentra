# Settings window

Mentra's settings are an ordinary window with a sidebar of twelve panes. It opens from the menu bar icon, from a right-click on the island, on the first launch, and when the user opens Mentra again while it runs. Closing it hides it, and it comes back on the pane it showed.

## Sub-features

- `settings-open` shows the window on a pane.
- `settings-close` hides the window and leaves nothing of Settings on the island.
- `settings-outline` draws a red outline around the closed notch while **Red Outline** under **Settings > General > Notch Size** is on. It starts off, and it stays when the window closes.
- `settings-permissions` shows each macOS permission in the same row: **Allowed**, or **Not Allowed** with **Allow…**. The button lets macOS ask. After a refusal the row lists the steps, and the button opens the page in System Settings.
- `settings-notch-size` makes the island wider or taller with the **Width** and **Height** sliders, and **Reset Size** puts it back.

## How to get to it (user POV)

- Choose **Settings…** from the menu bar icon, or press Command-Comma while its menu is open.
- Right-click the island and choose **Settings…**.
- Open Mentra from Finder or Spotlight while it runs.
- Launch Mentra for the first time.

## Driving it with mentra-verify

Preconditions:

- A run launched with `mentra-verify launch --seed music.source -string spotify`, and `mentra-verify doctor` exits 0.
- `mentra-verify expect idle 45` succeeds.

- **Open a pane (debug stand-in for the menu item).** Run `mentra-verify cmd "settings general"`, wait a second, and run `mentra-verify shot settings-open settings`. The picture shows **General** lit in the sidebar and the sections **Behavior**, **Display** and **Notch Size**. The other panes are `music`, `equalizer`, `overlays`, `lockScreen`, `faceUnlock`, `calendar`, `weather`, `shelf`, `clipboard`, `agents` and `about`.
- **Permissions (debug stand-in for macOS).** Run `mentra-verify cmd "permission PAGE denied"` for the pages `Accessibility`, `Camera`, `Calendars`, `Reminders`, `Media`, `AudioCapture`, `Pasteboard` and `LocationServices`. They are the addresses of System Settings without `Privacy_`. Photograph `overlays`, `faceUnlock`, `calendar`, `weather`, `music` and `clipboard` with `mentra-verify cmd "settings PANE"` and `mentra-verify shot permissions-PANE settings`. Launch with `--seed calendar.showsReminders -bool true --seed clipboard.enabled -bool true --seed weather.usePreciseLocation -bool true` and a seeded `weather.manualCity` to see every row. Each row reads **Allow…**, an orange triangle and `Not Allowed`, and the steps stand in whole lines below it. With `notAsked` the steps are gone. With `allowed` the row reads a green check and `Allowed`, without a button. The rows of all panes look alike. Never pretend that `AudioCapture` is allowed while the equalizer is on.
- **Nothing leaks onto the island.** With the window open on General, run `mentra-verify shot settings-outline-default`. The size is the one of `mentra-verify shot` before the window opened, such as `island=194x24`, and the picture shows no red.
- **Red Outline on (debug stand-in for the switch).** Run `mentra-verify cmd "pref island.showNotchOutline true"`, wait half a second, and run `mentra-verify shot settings-switch-on settings` and `mentra-verify shot settings-outline-on`. The switch beside **Red Outline** is on. The island is wider, such as `island=202x24`, because the outline runs around it in red.
- **Close (real path for the close button's action).** Run `mentra-verify cmd "settings close"`, wait a second, and run `mentra-verify windows settings-closed`. The line with `role=window` reads `onscreen=0`. Run `mentra-verify shot settings-outline-closed`. The outline is still there, because its switch is on.
- **Red Outline off.** Run `mentra-verify cmd "pref island.showNotchOutline false"`, wait half a second, and run `mentra-verify shot settings-outline-off`. The size is back to the first one, without red.
- **Notch size.** Run `mentra-verify cmd "pref island.notchWidthAdjust 20"`, wait a second, and run `mentra-verify shot settings-width`. The island is 20 points wider. Put it back with `mentra-verify cmd "pref island.notchWidthAdjust 0"`.

## Gotchas

- Closing the window only hides it, so SwiftUI never runs `.onDisappear` of the pane it shows. In 1.4.0 the outline was switched off there, and it stayed on the island over every app until Mentra restarted. Check the island again after every close.
- `pref` writes the preference, not the control. The picture of the window proves that the control follows it. A click on the control needs a person and a copy launched with `--visible`.
- After a `defaults write` from a shell, a running copy redraws nothing until it writes a preference itself. Use `pref`.
- Never try to press a control by its position in the window. **Launch at Login** sits below **Notch Size**, and pressing it registers a login item.
- `--first-launch` opens the window on General without a command, as on a first launch.
- `open "<run>/app/Mentra.app"` asks the running copy to show the window, which is the real path for opening Mentra again. It takes the focus.
- The Equalizer and Face Unlock panes only show their controls here. Don't turn them on.
- With `real`, **Allow…** makes macOS ask or opens System Settings in front of the user, so leave that click to a person. For control of the Mac, `/usr/bin/log show --last 2m --predicate 'subsystem == "com.apple.accessibility.per-app-access"'` then shows the request. `phase=notEntitled` means that macOS opened no dialog.
- `Tools/test-permissions.sh` checks what a click does and when a row changes, in about three seconds and without the app. Run it first after a change in `Mentra/Core/Permissions`.
- Every launch of a copy lists it for 8 minutes under **Recently Requested** in System Settings, as a second Mentra. Stop the copy before the user gives the permission to their own Mentra.
