# How Mentra works

This page explains the design of Mentra's core and the reasons behind it. For building and running the app, see [README.md](README.md).

## One window per screen, never resized

Each chosen screen gets one `IslandPanel` (`Mentra/Island/IslandPanel.swift`). It is a borderless, non-activating `NSPanel` at window level `mainMenu + 3`, which puts it above the menu bar and below pop-up menus. The panel has a fixed size, big enough for the expanded island and its shadow, and is pinned to the top center of the screen. SwiftUI animates the island inside it. Resizing a window frame on every animation step stutters, and animating a shape inside a fixed window does not.

A fixed transparent window would swallow clicks meant for the menu bar under it. So `IslandWindowController` watches the pointer with global and local `NSEvent` monitors and sets `ignoresMouseEvents` to `true` whenever the pointer is outside the island's current shape. Hover detection and file drops read the same rectangle, `IslandModel.interactiveRect(on:)`, so "hovered", "clickable" and "droppable" can never disagree.

## The island shows one derived presentation

`IslandModel` stores only the user's intent: whether the pointer hovers, whether the island is expanded, which page is selected, and which drop zone a file drag is over. What the island shows is computed in `IslandModel.presentation`:

1. The drop zones, while files are dragged over the island.
2. Otherwise expanded, if the user opened it.
3. Otherwise the current overlay, if one is showing.
4. Otherwise the primary live activity, if any.
5. Otherwise idle, which matches the hardware notch.

Each presentation maps to one `IslandSize`, and `NotchMetrics` turns a size into points for the current screen. No flag such as `isShowingOverlay` exists to fall out of sync with the others.

While the island is expanded, overlays show as a small badge in its header instead of collapsing the panel. Pressing a volume key while reading the weather page does not close it.

## Overlays and live activities

An overlay (`Mentra/Core/Overlay.swift`) is a transient event such as a volume change or AirPods connecting. Every monitor posts to the one `OverlayCenter`. A newer overlay replaces the current one and restarts its timer, so holding a volume key keeps a single overlay alive and updates it in place. Each overlay payload type lives in its feature's folder. The `Overlay` enum only names them.

A live activity (`Mentra/Core/LiveActivity.swift`) is ongoing work, such as music playing or a coding agent running. Each feature reports an `ActivityCandidate` with an urgency (`ambient` or `attention`) and the time it last changed. `LiveActivity.primary(among:)` picks the one the compact island shows.

## Files dropped on the island

A file dragged from another app reaches the island through the same mouse passthrough as hover. `pointerMoved` runs on global `leftMouseDragged` events as well as `mouseMoved`, so while a drag is over the island's shape, the window stops ignoring the mouse and AppKit routes the drag to it.

`IslandHostingView` is the drop target. It takes a drag only while the pointer is inside `IslandModel.interactiveRect(on:)`. The window is wider and taller than the open island, and without that test a drop on the transparent margin would land in Mentra instead of the window underneath. The view also refuses a drag that Mentra started itself, which has a `draggingSource`, so a file dragged out of the Shelf page leaves the page in place.

For a drag it accepts, the view reports the zone under the pointer to `IslandModel.dropZone`. The left half of the island is Shelf, and the right half is AirDrop. `performDragOperation` reads the file URLs from the drag pasteboard and hands them to the model in the same call, so the island goes from the drop zones to the Shelf page, or closes for AirDrop, in one step. When hover ends, the model clears the zone too, because a drag that left the island's rectangle is over nothing.

The drop target is AppKit code rather than SwiftUI's `onDrop`. `ImageRenderer` draws `onDrop` as a yellow placeholder, which marked every Debug snapshot. `onDrop` also delivers `NSItemProvider`s that load asynchronously, which left a gap between a drop and its result.

The shelf keeps its files in memory only. Each item holds a bookmark, so it follows a file that is moved or renamed while Mentra runs. Saving the shelf would mean resolving those files again at launch. For files in Downloads, Desktop or Documents, macOS can then ask for folder access with nothing on screen to explain why.

## Features own their folders

Each feature in `Mentra/Features` owns its service, its views, its payload types and its preferences:

| Folder | Owns |
| --- | --- |
| `NowPlaying` | Music metadata, playback controls, lyrics, output device menu |
| `HUD` | Volume and brightness keys and their overlays |
| `System` | Battery, AirPods and Focus overlays |
| `Weather` | The weather page |
| `Agent` | Coding agent activity from Claude Code hooks |
| `Shelf` | Files dropped on the island, the Shelf page, the drop zones and AirDrop |
| `Equalizer` | Per-app EQ curves, applied through a Core Audio process tap |
| `LockScreen` | The Now Playing card above the lock screen |
| `FaceUnlock` | Face enrollment, the scan with liveness, and typing the password |

The core never reads a feature's internals. It only uses the names the island renders: a service with `start()`, and views that take the service and the `NotchMetrics`.

## Preferences are declared once

Every preference is a `PrefKey` with a name and a default, declared as a `static let` on `Prefs` in the folder that uses it. SwiftUI views bind with `@AppStorage(Prefs.someKey)`, and other code reads `Prefs.get(Prefs.someKey)`. The key name and the default live in one place.

`AppDelegate` rebuilds the island windows only when a preference that shapes them changes. `UserDefaults.didChangeNotification` fires for every key, including writes SwiftUI makes for its own reasons. An early build rebuilt on every notification. The menu bar icon's `isInserted` binding writes on every scene update, so the app looped at 55% CPU. The fix compares a `WindowConfig` snapshot first, and the menu bar binding writes only real changes.

## Now Playing needs a helper process

Since macOS 15.4, MediaRemote returns now-playing data only to Apple-signed clients. A test on macOS 27.3 confirmed it: Mentra's own process gets an empty dictionary, while the same code loaded into `/usr/bin/perl` reads the title, artist, timing and source app. So the `MentraBridge` framework is built as a separate target, embedded in the app, and loaded by `/usr/bin/perl` through `DynaLoader`. It streams JSON lines that Mentra parses into typed values at that boundary. `Tools/NowPlayingProbe` publishes a silent fake track, so you can test this path without playing audio.

## Child processes are read line by line, never with `FileHandle.bytes`

Mentra reads two long-running child processes: the Now Playing bridge in perl, and `log stream`, which reports Focus changes. `FileHandle.bytes` serves every handle in the app from one reader. While one quiet pipe waits for data through it, every other read through it waits too. During development, the Focus history read waited 26 seconds behind the quiet `log stream` read, until that stream exited. Both readers now use `FileHandle.lines()` (`Mentra/Core/PipeLines.swift`), which reads each handle with its own readability handler.

## Lock-screen windows live in a private Space

macOS has no public API to draw over the lock screen. `LockScreenSpace` (`Mentra/Core/LockScreenSpace.swift`) creates one window-server Space at absolute level 400, above the lock screen's own Space, and moves lock-screen windows into it. Every window attached there is a borderless, non-activating panel that never becomes key, so the password field keeps keyboard focus.

Two of the private functions involved, `SLSShowSpaces` and `SLSSpaceAddWindowsAndRemoveFromSpaces`, return nothing. An early version read a result from them and got a leftover register value. `attach` now asks the window server which Spaces hold the window, and reports success only when Mentra's Space is among them.

`LockStateMonitor` (`Mentra/Core/LockStateMonitor.swift`) is the one source of truth for the lock state. It reads `CGSessionCopyCurrentDictionary()` and uses the lock notifications only as a cue to look again.

## Full screen is detected by Space type

On a notched display, a maximized window has the same frame as a full-screen window, so window bounds cannot tell them apart. An early version hid the island whenever a maximized Safari window was in front. Mentra now asks the window server for the type of each display's current Space (`SLSCopyManagedDisplaySpaces`). Type 4 is a full-screen Space.

## Debug builds can be driven by scripts

Debug builds listen for the distributed notification `app.mentra.debug` (`Mentra/App/DebugCommands.swift`). `Tools/mentra-debug.sh` sends commands that post sample overlays, expand or collapse the island, act out a file drag or drop, dump its state, or render it to a PNG with `ImageRenderer`. Rendering needs no screen-recording permission, so the island can be checked from a terminal.
