---
name: verify-mentra
description: Prove a change to Mentra, the macOS notch "Dynamic Island" menu bar app, in the real running app. Launches an isolated Debug copy beside the user's own Mentra, drives it through the Debug-only command channel and real system inputs (a fake Now Playing track, the system volume, Claude Code hook events), and captures state logs, real pixels, films of the island's animations, CPU use and side effects as evidence. The copy stays out of the user's sight. Use it whenever a change to the island, its animations, overlays, Now Playing, the Agents page, the Calendar page, the Clipboard page, the weather page, the settings window, Mentra's CPU use or its own updates has to be shown working, not just building.
---

# Verify Mentra

Mentra is a menu bar app (no Dock icon). What the user touches is **the island**: a borderless panel over the notch of the built-in display that grows for overlays (volume, brightness, battery, AirPods, Focus, Up Next), live activities (music, coding agents) and opens into pages (Now Playing, Calendar, Weather, Agents). There is also a settings window and a menu bar menu.

An agent on this Mac **cannot hover, click, swipe or type**: the agent's process has no Accessibility access (`AXIsProcessTrusted()` is false), which macOS requires for synthesizing input. So every recipe drives Mentra through one of these instead:

| Driver | What it reaches | Kind of proof |
| --- | --- | --- |
| Debug channel (`Tools/mentra-debug.sh`, distributed notification `app.mentra.debug`, Debug builds only) | `post`, `expand`, `collapse`, `hover`, `page`, `agent`, `drag`, `drop`, `shelf`, `lockcard`, `queue`, `queueview`, `key`, `shuffle`, `repeat`, `upnext`, `transition`, `quality`, `update`, `calendar`, `clipboard`, `settings`, `pref`, `state`, `snapshot`, `shot`, `film` (see `Mentra/App/DebugCommands.swift`) | Debug stand-in: calls the same model methods as the pointer, the keys and the monitors, but skips hit-testing, gesture tracking and preference filtering. `transition` and `quality` instead edit what the playing app reports, and `pref` writes the preference that a control in Settings writes. `snapshot`, `shot` and `film` only look. |
| `mentra-verify probe` (`Tools/NowPlayingProbe`) | The system Now Playing, with a playback queue under `--queue` → MentraBridge in perl → the music island, and queue commands from Mentra back to the probe through MediaRemote | Real path |
| `mentra-verify volume bump` | The default output device's volume → Mentra's CoreAudio observer → volume overlay | Real path |
| `mentra-verify release` | A signed disk image on a local server → Mentra's download, signature checks, install and relaunch | Real path (the server and the new version are stand-ins) |
| `mentra-verify hook` | Mentra's own Claude Code hook script → its event inbox → the Agents page | Real path (minus Claude Code itself) |
| Preferences seeded before launch (`launch --seed`) | Any setting, as if the user had changed it in Settings | Real path for the setting's effect, not for the settings UI |

The per-feature recipes are in [features/README.md](features/README.md). Read it before driving a feature.

## Ground rules

- **The user's own Mentra is running** (`/Applications/Mentra.app`, a Release build). Never quit, kill or reconfigure it. Never run `Tools/run.sh` for verification: it runs `pkill -x Mentra`, which kills the user's Mentra. Never `pkill` or `killall` anything named Mentra.
- **Never launch `build/DerivedData/Build/Products/Debug/Mentra.app` directly.** It shares the user's preferences domain `app.mentra.Mentra`, agent inbox, `~/.claude` and login keychain: at startup it takes over the user's agent inbox (`mentra.pid`), starts the equalizer if the user turned it on, and asks for the user's Face Unlock keychain item. Always go through `mentra-verify launch`.
- **Never answer, dismiss or click a macOS dialog** (keychain, privacy, screen recording). If one appears, stop and tell the user what it asks and which step raised it. `launch` and `doctor` report dialogs that opened after launch.
- **Leave these alone:** Face Unlock (camera and keychain), the Equalizer (system audio recording, and it changes what the user hears), Launch at Login (registers a login item), Reset All Settings, and locking the Mac.
- **One verification instance at a time.** The debug channel is machine-wide, so a second Debug build of Mentra (the user's own Xcode run, or a run from another checkout) would receive every command too. `launch` refuses then; ask the user to quit that build. A throwaway build that listens under another name can run beside a verification.

Below, `mentra-verify` is `.claude/skills/verify-mentra/scripts/mentra-verify`. Agent shells start fresh on every call and parse a command before running it, so an alias does not work. Start every shell command that uses it with this line instead:

```bash
export PATH="$(git rev-parse --show-toplevel)/.claude/skills/verify-mentra/scripts:$PATH"
```

## Launch

```bash
mentra-verify build
```

```bash
mentra-verify launch
```

`build` runs `Tools/build.sh Debug` (about 20 s when little changed) and prints `BUILD SUCCEEDED: build/DerivedData/Build/Products/Debug/Mentra.app`. `launch` then:

1. Refuses if a run is already recorded, if there is no Debug build, if a source under `Mentra/` changed after that build, or if another Debug build of Mentra is running.
2. Copies the build to `build/verify/runs/<stamp>/app/Mentra.app` and sets its bundle ID to `app.mentra.Mentra.verify`, so its preferences live in their own domain.
3. Re-signs the copy with the same Apple Development identity Xcode used, read from the build's own certificate. An ad-hoc signature does not run: the Debug executable loads `Mentra.debug.dylib`, and library validation requires both to have the same team.
4. Empties the `app.mentra.Mentra.verify` domain, sets `app.hasLaunchedBefore` so the settings window does not open, turns the player shortcuts off (`music.shortcutsEnabled`, so the copy's open Now Playing page never takes the user's keyboard focus), hides the player's left buttons (`music.leftButton`, because in a copy launched with `--visible` their AppleScript would make macOS ask the user for Automation access), turns haptics and the lock-screen card off, hides the copy and its menu bar icon (`debug.hidden` and `app.showMenuBarIcon`, see [Hidden by default](#hidden-by-default)), makes the copy quit by itself after an hour (`debug.quitAfter`, in seconds), and writes each `--seed KEY -TYPE VALUE` with `defaults write`, such as `--seed agent.claudeCode -bool true`. `--first-launch` leaves `app.hasLaunchedBefore` unset, so Mentra opens its settings window as on a first launch. `--version X.Y.Z` makes the copy say it is that version, so newer releases count as updates.
5. Starts the copy with `open -n -g -F --env HOME=<run>/home --env CFFIXED_USER_HOME=<run>/home`. `CFFIXED_USER_HOME` moves Application Support, Caches and `~/.claude` into the run. `HOME` also drops the login keychain from the copy's search list, so Face Unlock's start-up read finds nothing and macOS asks nothing. Neither variable moves preferences (cfprefsd ignores both), which is why the copy needs its own bundle ID.
6. Waits until the debug channel answers `state`, about one second after the process starts.

It is ready when it prints:

```text
READY pid=<pid> run=<repo>/build/verify/runs/<stamp>
testing: <repo>/build/DerivedData/Build/Products/Debug/Mentra.app (<git rev> with <count> changed files)
state: presentation=idle expanded=false hovering=false focus=false shelf=0 changes=0 playing=false track="" queue=0 abilities=none quality=none transition=none inTransition=false shuffle=none repeat=none keyFocus=false queueView=false update=checking clips=0 pins=0 vault=open board=none
id=<window> role=island onscreen=1 display=builtin x=410 y=0 w=692 h=264 hidden=1 desktops=0 owner=Mentra pid=<pid> title=
```

The first state can be `activity.nowPlaying` instead of `idle` when the user played media recently: Now Playing is system-wide. A `WARNING: a system dialog opened during launch` line means stop and tell the user.

### Hidden by default

The copy's windows sit behind the desktop picture. The user never sees them, no click or pointer reaches them, and opening Settings does not take the focus. They still draw, animate and cost the same as visible ones, so `shot`, `film`, `moves` and `cpu` tell the truth about them. On 2026-12-25 a copy that switched between hidden and on show every 3 seconds ran the same 84M instructions a second in both, on 1.4.0 with an agent at work. `doctor` reads the real order of the windows and fails when the desktop picture does not cover the island.

Nobody can see a hidden copy to quit it. So a copy quits by itself an hour after launch, and `stop` finds one whose pid was never recorded by its path.

`mentra-verify launch --visible` puts the copy over the notch, on top of the user's own island. Use it only to prove the window's level, or when a person tries the copy by hand. Tell the user first, and stop it soon.

### Another build

`MENTRA_VERIFY_APP=/path/to/Mentra.app mentra-verify launch` runs that Debug build instead of `build/DerivedData`. The run remembers it, and `launch` and `doctor` name the build under test. Use it to run a check on older code, where the check has to fail. Code from before 2026-12-25 does not know `shot`, `film`, `moves`, `cpu`, `settings`, `pref` and `debug.hidden`. Before you build it, give it these parts of this checkout:

- `Mentra/App/DebugCapture.swift`, `Mentra/App/DebugCommands.swift` and `Mentra/Island/WindowServerLoop.swift`, whole.
- Every line under `#if DEBUG` that names `HiddenCopy`, in the function where it stands here.
- `window` in the debug extension of `IslandWindowController`, and the debug extension of `SettingsWindowController`.

## Doctor

```bash
mentra-verify doctor
```

Read-only. Run it after launch and whenever something looks off. Each line is `PASS`, `WARN` or `FAIL`, and the exit code is non-zero on any `FAIL`. It checks that the recorded pid runs this run's copy, the bundle ID and signature, which build the copy is (`WARN` when that build or a source changed since: build, stop and launch again), that no other Debug Mentra listens on the channel, that exactly one instance answers `state`, that the island window is on screen at the top of a display, that the desktop picture covers it (`WARN` for a copy launched with `--visible`), that the user's agent inbox does not name the run's pid, and that no keychain or privacy dialog opened since launch.

## Drive

| Command | Does |
| --- | --- |
| `mentra-verify state [LABEL]` | Prints `presentation=<id> expanded=<bool> hovering=<bool> focus=<bool> shelf=<count> changes=<count> playing=<bool> track="<title>" queue=<count> abilities=<list\|none> quality=<title\|none> transition=<start-end/style\|none> inTransition=<bool> shuffle=<on\|off\|none> repeat=<off\|all\|one\|none> keyFocus=<bool> queueView=<bool> update=<state>` and appends it with the time and LABEL to `evidence/state.log`. Fails if more than one instance answers. |
| `mentra-verify expect PRESENTATION [SECONDS]` | Polls `state` until the presentation matches (default 10 s), and logs it. Use it instead of fixed sleeps. `expect FIELD=VALUE` waits for any other field, written as `state` prints it, such as `expect "update=ready(9.9.9)" 30` or `expect 'track="Mentra Probe Song"' 8`. |
| `mentra-verify cmd "COMMAND"` | Sends one debug command and logs it: `post volume\|brightness\|power\|airPods\|focus\|upNext`, `dismiss`, `expand`, `collapse`, `hover on\|off`, `page nowPlaying\|calendar\|weather\|agent\|shelf\|clipboard`, `agent working\|needsYou\|done\|end`, `drag shelf\|airDrop\|end`, `drop shelf\|airDrop PATH[\|PATH…]`, `shelf clear`, `lockcard on\|off`, `queue play\|remove N`, `queue move N M`, `queueview on\|off`, `key playPause\|nextTrack\|previousTrack\|volumeUp\|volumeDown\|close`, `shuffle press\|on\|off`, `repeat press\|off\|all\|one`, `upnext`, `transition on\|off`, `quality lossless\|hires\|atmos\|none`, `update check\|download\|cancel\|restart`, `calendar COMMAND` (see [features/calendar.md](features/calendar.md)), `clipboard COMMAND` (see [features/clipboard.md](features/clipboard.md)), `settings PANE\|close`, `permission PAGE notAsked\|allowed\|denied\|real`, `pref KEY VALUE`. `queue`, `shuffle` and `repeat` act only on the probe. `permission` makes the copy behave as if macOS had given that answer, and `real` ends it (see [features/settings.md](features/settings.md)). `pref` refuses to write the user's own preferences. See [features/now-playing.md](features/now-playing.md). |
| `mentra-verify snapshot NAME` | Renders the island as it is now to `evidence/NAME.png` and waits for the file. |
| `mentra-verify windows [NAME]` | Lists the instance's windows (id, role, on screen, display, frame, and on how many desktops and full-screen apps each one is); with NAME, saves to `evidence/NAME.txt`. |
| `mentra-verify probe [SECONDS] [OPTIONS]` | Publishes the silent 200 s track "Mentra Probe Song" by "Probe Artist" for SECONDS (default 30). `--artwork` adds a cover. `--queue` adds five queued songs, "Queued Song 1" to "Queued Song 5" (`probe-1` to `probe-5`), and takes play, remove and reorder commands. The probe always takes shuffle and repeat, and reverses its queue while shuffle is on. `--format lossless\|hires\|atmos` gives the song an audio format, and `--transition` an audible transition from 190 s to 198 s. `--elapsed SECONDS` starts the song there instead of at 12 s. With `--queue`, `--format` or `--transition`, the song has no artwork. |
| `mentra-verify volume bump` / `volume restore` | Moves the system output volume 3 points, then puts it back. |
| `mentra-verify release X.Y.Z [--seconds N] [--broken KIND]` | Builds a stand-in for the next Mentra, an app of a few lines with the copy's bundle ID and certificate, and serves its disk image to this Mac only. `--seconds` slows the download. `--broken` publishes a release that Mentra must refuse: `missing`, `tampered`, `image-signer`, `app-signer` or `version`. See [features/updates.md](features/updates.md). |
| `mentra-verify hook FILE` | Runs one Claude Code hook payload (JSON) through the copy's installed hook script, and confirms Mentra read and deleted the event file. Needs `--seed agent.claudeCode -bool true` at launch. |
| `mentra-verify logs [DURATION]` | The instance's unified log (default last 10 minutes) and its stderr. |
| `mentra-verify shot NAME [settings]` | Saves the real pixels of the island's window, or of the open settings window, to `evidence/NAME.png`. For the island it prints its size and `CLEAN`; `HALO` when something shows around the solid shape, such as a shadow; or `EMPTY` when the picture shows no island. `HALO` and `EMPTY` exit with 1. |
| `mentra-verify film NAME "COMMAND" [SECONDS]` | Films the island's window at up to 120 frames a second, from a second before the debug command until SECONDS after it (default 1 s, at most 5). Keeps every frame in `evidence/NAME/`, lays out up to 18 of them in `evidence/NAME.png`, from the first change to the last, and prints `CLEAN`; `LEAK` when a frame shows something outside the solid shape; `JUMP` when the island goes more than half of its way between two frames, so a part of the animation is missing; `EMPTY` when a frame shows no island; or `STILL` when the command changed nothing but what already moved before it. All but `CLEAN` exit with 1. |
| `mentra-verify moves NAME [left\|right\|anywhere] [SECONDS]` | Films the island for a second plus SECONDS (default 2 s) without touching it, and prints the state and `MOVES`, or `FROZEN` and exit code 1 when nothing on that half of the island moved. The artwork and the agent's mark sit on the left, the level bars and the clock on the right. Name the half, because a running clock also moves. |
| `mentra-verify cpu [SECONDS] [LABEL]` | Measures the copy in the state it shows (default 6 s): CPU, instructions, wakeups and pointer moves a second. It waits out the first 12 s after launch, prints the state beside the numbers, and fails when the island shows anything else meanwhile, such as an overlay that came and went, another song or a pause. See [features/cpu-use.md](features/cpu-use.md). |

Presentations are `idle`, `overlay.volume|brightness|power|airPods|focus|upNext`, `activity.nowPlaying`, `activity.agent`, `activity.calendar`, `dropping` and `expanded.nowPlaying|calendar|weather|agent|shelf|clipboard`. `shelf=<count>` is the number of files on the shelf. `focus=true` means a Focus mode is on in macOS, read from the system log; while it is on, real battery, AirPods and Up Next overlays are hidden by default.

`changes` counts how often the island showed something else since the first `state`, overlays in the header of the open island included.

The music fields describe the song that shows. `playing=false` means it is paused, or that there is none. `queue` counts the songs after it, and `abilities` lists what its app accepts for them (`play`, `remove`, `reorder`), or `none` when the app shares no queue. `quality` is the song's badge. `transition` gives its transition into the next song as start and end in seconds, then MediaRemote's style. Style 3 is dead-air removal, which gets no animation. `inTransition=true` means the app mixes into the next song now. `shuffle` and `repeat` are the modes that the player's buttons show, or `none` when the app offers none. `keyFocus=true` means the island's key sink is the key window, as AppKit reports it, and `queueView=true` means the Now Playing page shows the queue.

The Calendar page adds `calendar` and `reminders` (`notAsked`, `allowed` or `denied`), `day`, `items` for the number of items on that day, and `side` (`month`, `event` or `newEvent`). `draft` is `none` or what Mentra understood from the typed text, as title, start, end, and `timed` or `allDay`. `featured` is the event of the closed island, `soon:"<title>"` or `running:"<title>"`. `takesText=true` means the form for a new event is open, and `fieldFocus=true` that its text field takes the keys.

The Clipboard page adds `clips` and `pins`, the numbers of recent and of pinned copies, and `vault`, which is `locked` when the saved copies cannot be opened. `board` is the plain text on the copy's own pasteboard, or `none`.

`update` is what **Settings > About** shows: `checking`, `checkFailed`, `upToDate`, `available(1.4.0)`, `downloading(1.4.0,42%)`, `verifying(1.4.0)`, `ready(1.4.0)`, `installing(1.4.0)` or `failed(1.4.0,<reason>)`, with the reason `download`, `untrusted`, `unpack` or `install`.

## Evidence

Everything lands in `build/verify/runs/<stamp>/evidence/` (gitignored), which `stop` keeps. `mentra-verify runs` lists the runs.

- `state.log`: every `state`, `expect`, `cmd` and `volume` step with its time and label, so the action and the resulting state sit side by side.
- `seeds.txt`: the preferences the run was launched with.
- `NAME.png` from `snapshot`, `shot`, `film` and `moves`, the frames of the last two in `NAME/`, `NAME.txt` from `windows`, `hook-N.json`: each payload sent.
- `../logs/`: the copy's stdout and stderr, `probe.log` (every remote command the probe received), `codesign.log`.

Proof standards:

- Exercise the real path where one exists (probe, volume, hook, seeded preferences, launch) and name the path in the report. A behavior proven only through a debug stand-in is reported as "debug stand-in", never as the user path. `post` passes `force: true`, so it skips the user's overlay settings and Focus filtering.
- Capture the action and the resulting state: a `state` (or `expect`) before and after each action, and a `snapshot` of the result. Open each PNG and describe what it shows; don't assume it.
- Verify side effects next to the render: the event file gone from the run's `events/` folder, `weather.json` under the run's Caches, preferences with `defaults read app.mentra.Mentra.verify`, and the user's own inbox and preferences untouched.
- `snapshot` renders `IslandView` with `ImageRenderer`. It needs no screen-recording access and never includes the user's own island, which Mentra draws at the same spot. AppKit-backed controls, such as the output device menu, come out as a yellow box with a 🚫 sign; that is the renderer, not the app.
- `windows` proves the real window: its frame and display, and with `--visible` its level. `shot` captures its real pixels. The copy captures its own windows, so macOS asks nothing and the user's own island is never in the picture.
- Pick the tool by the claim. `snapshot` draws the state again with another renderer, at two pixels per point on a light gradient, so it proves what the island says. `shot` proves what is on screen, AppKit controls included. Only `film` proves an animation: on 2026-12-25 the player page showed outside the island for 150 ms at every opening, and no `snapshot` could show it. Only `moves` proves that a looping mark still moves: `snapshot` draws the mark at rest, and a frozen mark costs `cpu` as little as a moving one.
- A new check has to fail once. Run it on code that has the defect, with `MENTRA_VERIFY_APP`, before you trust its `CLEAN`.

## Cleanup

```bash
mentra-verify stop
```

It stops the probe and the release server by their recorded pids, puts back a volume `bump` that was not restored, sends SIGTERM to the process that runs this run's executable (SIGKILL after 5 s), and waits for the copy's helpers: the Now Playing bridge exits with Mentra, and the Focus `log stream` watcher within 2 s. It then unregisters the copy from LaunchServices, deletes the `app.mentra.Mentra.verify` domain and its plist, and removes the run's `app/`, `home/` and `release/`. It keeps `evidence/`, `logs/` and `run.env`, and lists the evidence it kept.

Run it after every run, failed ones included; `launch` refuses while a run is recorded. It never touches a process it did not start.

## Helpers

- `scripts/mentra-verify`: every command above; `mentra-verify help` lists them.
- `scripts/release-server.py`: serves a stand-in release on 127.0.0.1, used by `mentra-verify release`.
- `scripts/pixels.swift`: judges the pictures of `shot`, `film` and `moves`. Compiled once into `build/verify/bin/`. On its own: `build/verify/bin/pixels shot FILE`, `build/verify/bin/pixels film FOLDER SHEET.png` or `build/verify/bin/pixels moves FOLDER SHEET.png left`.
- `scripts/cpu.swift`: the meter of `cpu`, compiled the same way. `build/verify/bin/cpu PID SECONDS` measures any process of the user, such as their own Mentra, and changes nothing in it.
- `scripts/windows.swift`: window facts from `CGWindowListCopyWindowInfo`, used by `mentra-verify`. On its own: `swift .claude/skills/verify-mentra/scripts/windows.swift pid <pid>` or `swift .claude/skills/verify-mentra/scripts/windows.swift owner SecurityAgent`.
- Reused from the repository: `Tools/build.sh`, `Tools/mentra-debug.sh` (the debug channel), and `Tools/NowPlayingProbe/main.swift`, which `probe` compiles once into `build/verify/bin/`.

## Gotchas

- System state leaks into the copy. Media the user plays shows as `activity.nowPlaying` (for 30 s after a pause by default), Focus comes from the system log, and any volume change shows an overlay. Use `expect` to reach the state a recipe needs instead of assuming `idle`.
- The user's own Mentra draws its island at the same place and reacts to the same system inputs: it shows the probe's track and the volume bump too.
- With `--visible`, the copy's island sits over the user's notch, and the user may be working. A real pointer over the notch hovers both islands, and a click anywhere outside an open island closes it, the copy's included. When a state shows `expanded=false` or `hovering=true` that no step caused, repeat the step and mention the interference in the report. Keep such runs short, and `collapse` before `stop`.
- With the player shortcuts on, the copy's open Now Playing page holds keyboard focus (`keyFocus=true`), and the keys the user types go to its island until it closes. `launch` turns them off for that reason. A run that checks them launches with `--seed music.shortcutsEnabled -bool true` and collapses right after each step on the page.
- Evidence can show the user's own media: the title and artwork of whatever they played last appear on the Now Playing page. Ask before sharing evidence outside this Mac.
- `focus` can read `false` for the first seconds after launch, until Mentra has read the Focus history from the system log.
- The copy is a snapshot of the build at launch. After a rebuild, `stop` and `launch` again; `doctor` warns when they differ.
- The copy has its own code identity and no permissions: no Accessibility (the HUD runs in passive mode, so volume keys stay with macOS), no Camera or Automation. Use `permission` to show their states. In a copy **Allow…** only pretends that the user agreed, and `DeviceLocator` never reads the location (`Permissions.isTestCopy`). On 2027-01-02 two runs read where the user was. The first one opened a dialog of macOS, and the user clicked **Allow** because it named Mentra. The identity `app.mentra.Mentra.verify` may still have that permission on this Mac. No code keeps a copy from the camera or the system audio, so leave Face Unlock and the equalizer off.
- MusicKit is tied to the App ID `app.mentra.Mentra`, and the copy's keychain has no developer token, so Apple Music motion artwork cannot be verified with the copy.
- Without a seeded city, the weather page asks `ipapi.co` for the user's city from their IP address. Seed `weather.manualCity` (see [features/weather.md](features/weather.md)).

Last proven end to end on 2026-12-19, on macOS 27.3 with Xcode 27.3, beside a running Mentra 1.0.0 from `/Applications`: build, launch, doctor, the full Agents journey through the hook script, stop, and all evidence still present afterwards. The same day's runs also exercised every step of the island, overlay and weather recipes, and of the Now Playing recipes that came before the queue. `launch --first-launch` and `shot` were not exercised. On 2026-12-20, runs on the same Mac proved the queue, Up Next, quality, AutoMix and key focus steps of the Now Playing recipe. They showed the probe's queue, format and transition in `state`, `queue move`, `remove` and `play` reaching the probe, `queueview`, the close action leaving the queue and then the island, `keyFocus` turning true and false, and `key nextTrack` reaching the probe. They also showed the Up Next card on its own timer and through `upnext`, and the AutoMix and quality renders. A read of the user's paused Music gave `queue=7 abilities=play,remove,reorder quality=none transition=59.5-61.5/3`. Not exercised: a real pointer or key press, the right-click menus, the artwork click, the Nothing Playing button, and anything that needs Last.fm. On 2026-12-24, a run beside Mentra 1.3.0 proved every step of the updates recipe. On 2026-12-25, runs on an external display without a notch proved the hidden copy, `--visible`, `--first-launch`, `shot`, `film`, `cpu`, the edge and motion steps of the island recipe, every step of the settings recipe, and the four states of the CPU recipe. The same steps failed on 1.4.0 as they should: `LEAK` while the island opened and closed, `HALO` around the AirPods card, the red outline still there after Settings closed, and 17.9% with an agent at work. That evening each check of the tool met a case it has to refuse, on the same display, and refused it: `moves` a build whose marks were frozen on purpose, `film` a command that did nothing while the mark and the bars moved, `cpu` an overlay that came and went and a song that ended, `doctor` a copy that the desktop picture did not cover, and `launch` a build older than its sources. `stop` ended a copy whose pid was missing from the record, and a forgotten copy quit by itself. On 2026-12-26, `shot`, `film`, `moves` and `cpu` ran on a MacBook Pro's own display, at two pixels per point, with the same verdicts, and `film` refused a command that did nothing while the mark moved.
