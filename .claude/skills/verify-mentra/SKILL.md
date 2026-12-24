---
name: verify-mentra
description: Prove a change to Mentra, the macOS notch "Dynamic Island" menu bar app, in the real running app. Launches an isolated Debug copy beside the user's own Mentra, drives it through the Debug-only command channel and real system inputs (a fake Now Playing track, the system volume, Claude Code hook events), and captures state logs, island renders and side effects as evidence. Use it whenever a change to the island, overlays, Now Playing, the Agents page, the weather page or Mentra's own updates has to be shown working, not just building.
---

# Verify Mentra

Mentra is a menu bar app (no Dock icon). What the user touches is **the island**: a borderless panel over the notch of the built-in display that grows for overlays (volume, brightness, battery, AirPods, Focus, Up Next), live activities (music, coding agents) and opens into pages (Now Playing, Weather, Agents). There is also a settings window and a menu bar menu.

An agent on this Mac **cannot hover, click, swipe or type**: the agent's process has no Accessibility access (`AXIsProcessTrusted()` is false), which macOS requires for synthesizing input. So every recipe drives Mentra through one of these instead:

| Driver | What it reaches | Kind of proof |
| --- | --- | --- |
| Debug channel (`Tools/mentra-debug.sh`, distributed notification `app.mentra.debug`, Debug builds only) | `post`, `expand`, `collapse`, `hover`, `page`, `agent`, `drag`, `drop`, `shelf`, `lockcard`, `queue`, `queueview`, `key`, `upnext`, `transition`, `quality`, `update`, `state`, `snapshot` (see `Mentra/App/DebugCommands.swift`) | Debug stand-in: calls the same model methods as the pointer, the keys and the monitors, but skips hit-testing, gesture tracking and preference filtering. `transition` and `quality` instead edit what the playing app reports. |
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
- **One verification instance at a time.** The debug channel is machine-wide, so a second Debug build of Mentra (the user's own Xcode run, or a run from another checkout) would receive every command too. `launch` refuses then; ask the user to quit that build.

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

1. Refuses if a run is already recorded, if there is no Debug build, or if another Debug build of Mentra is running.
2. Copies the build to `build/verify/runs/<stamp>/app/Mentra.app` and sets its bundle ID to `app.mentra.Mentra.verify`, so its preferences live in their own domain.
3. Re-signs the copy with the same Apple Development identity Xcode used, read from the build's own certificate. An ad-hoc signature does not run: the Debug executable loads `Mentra.debug.dylib`, and library validation requires both to have the same team.
4. Empties the `app.mentra.Mentra.verify` domain, sets `app.hasLaunchedBefore` so the settings window does not open, turns the player shortcuts off (`music.shortcutsEnabled`, so the copy's open Now Playing page never takes the user's keyboard focus), and writes each `--seed KEY -TYPE VALUE` with `defaults write`, such as `--seed agent.claudeCode -bool true`. `--first-launch` leaves `app.hasLaunchedBefore` unset, so Mentra opens its settings window as on a first launch (and takes the focus). `--version X.Y.Z` makes the copy say it is that version, so newer releases count as updates.
5. Starts the copy with `open -n -g -F --env HOME=<run>/home --env CFFIXED_USER_HOME=<run>/home`. `CFFIXED_USER_HOME` moves Application Support, Caches and `~/.claude` into the run. `HOME` also drops the login keychain from the copy's search list, so Face Unlock's start-up read finds nothing and macOS asks nothing. Neither variable moves preferences (cfprefsd ignores both), which is why the copy needs its own bundle ID.
6. Waits until the debug channel answers `state`, about one second after the process starts.

It is ready when it prints:

```text
READY pid=<pid> build=<git rev> run=<repo>/build/verify/runs/<stamp>
state: presentation=idle expanded=false hovering=false focus=false shelf=0 track="" queue=0 abilities=none quality=none transition=none inTransition=false keyFocus=false queueView=false update=checking
id=<window> role=island onscreen=1 display=builtin x=410 y=0 w=692 h=264 owner=Mentra pid=<pid> title=
```

The first state can be `activity.nowPlaying` instead of `idle` when the user played media recently: Now Playing is system-wide. A `WARNING: a system dialog opened during launch` line means stop and tell the user.

## Doctor

```bash
mentra-verify doctor
```

Read-only. Run it after launch and whenever something looks off. Each line is `PASS`, `WARN` or `FAIL`, and the exit code is non-zero on any `FAIL`. It checks that the recorded pid runs this run's copy, the bundle ID and signature, that the copy matches the current Debug build (`WARN` after a rebuild: stop and launch again), that no other Debug Mentra listens on the channel, that exactly one instance answers `state`, that the island window is on screen at the top of a display, that the user's agent inbox does not name the run's pid, and that no keychain or privacy dialog opened since launch.

## Drive

| Command | Does |
| --- | --- |
| `mentra-verify state [LABEL]` | Prints `presentation=<id> expanded=<bool> hovering=<bool> focus=<bool> shelf=<count> track="<title>" queue=<count> abilities=<list\|none> quality=<title\|none> transition=<start-end/style\|none> inTransition=<bool> keyFocus=<bool> queueView=<bool> update=<state>` and appends it with the time and LABEL to `evidence/state.log`. Fails if more than one instance answers. |
| `mentra-verify expect PRESENTATION [SECONDS]` | Polls `state` until the presentation matches (default 10 s), and logs it. Use it instead of fixed sleeps. `expect FIELD=VALUE` waits for any other field without spaces, such as `expect "update=ready(9.9.9)" 30`. |
| `mentra-verify cmd "COMMAND"` | Sends one debug command and logs it: `post volume\|brightness\|power\|airPods\|focus\|upNext`, `dismiss`, `expand`, `collapse`, `hover on\|off`, `page nowPlaying\|weather\|agent\|shelf`, `agent working\|needsYou\|done\|end`, `drag shelf\|airDrop\|end`, `drop shelf\|airDrop PATH[\|PATH…]`, `shelf clear`, `lockcard on\|off`, `queue play\|remove N`, `queue move N M`, `queueview on\|off`, `key playPause\|nextTrack\|previousTrack\|volumeUp\|volumeDown\|close`, `upnext`, `transition on\|off`, `quality lossless\|hires\|atmos\|none`, `update check\|download\|cancel\|restart`. `queue` acts only on the probe's queue. See [features/now-playing.md](features/now-playing.md). |
| `mentra-verify snapshot NAME` | Renders the island as it is now to `evidence/NAME.png` and waits for the file. |
| `mentra-verify windows [NAME]` | Lists the instance's windows (id, role, on screen, display, frame); with NAME, saves to `evidence/NAME.txt`. |
| `mentra-verify probe [SECONDS] [OPTIONS]` | Publishes the silent 200 s track "Mentra Probe Song" by "Probe Artist" for SECONDS (default 30). `--artwork` adds a cover. `--queue` adds five queued songs, "Queued Song 1" to "Queued Song 5" (`probe-1` to `probe-5`), and takes play, remove and reorder commands. `--format lossless\|hires\|atmos` gives the song an audio format, and `--transition` an audible transition from 190 s to 198 s. `--elapsed SECONDS` starts the song there instead of at 12 s. With `--queue`, `--format` or `--transition`, the song has no artwork. |
| `mentra-verify volume bump` / `volume restore` | Moves the system output volume 3 points, then puts it back. |
| `mentra-verify release X.Y.Z [--seconds N] [--broken KIND]` | Builds a stand-in for the next Mentra, an app of a few lines with the copy's bundle ID and certificate, and serves its disk image to this Mac only. `--seconds` slows the download. `--broken` publishes a release that Mentra must refuse: `missing`, `tampered`, `image-signer`, `app-signer` or `version`. See [features/updates.md](features/updates.md). |
| `mentra-verify hook FILE` | Runs one Claude Code hook payload (JSON) through the copy's installed hook script, and confirms Mentra read and deleted the event file. Needs `--seed agent.claudeCode -bool true` at launch. |
| `mentra-verify logs [DURATION]` | The instance's unified log (default last 10 minutes) and its stderr. |
| `mentra-verify shot NAME` | Captures the island window's real pixels with `screencapture`. Only with the user's consent, see Evidence. |

Presentations are `idle`, `overlay.volume|brightness|power|airPods|focus|upNext`, `activity.nowPlaying`, `activity.agent`, `dropping` and `expanded.nowPlaying|weather|agent|shelf`. `shelf=<count>` is the number of files on the shelf. `focus=true` means a Focus mode is on in macOS, read from the system log; while it is on, real battery, AirPods and Up Next overlays are hidden by default.

The music fields describe the song that shows. `queue` counts the songs after it, and `abilities` lists what its app accepts for them (`play`, `remove`, `reorder`), or `none` when the app shares no queue. `quality` is the song's badge. `transition` gives its transition into the next song as start and end in seconds, then MediaRemote's style. Style 3 is dead-air removal, which gets no animation. `inTransition=true` means the app mixes into the next song now. `keyFocus=true` means the island's key sink is the key window, as AppKit reports it, and `queueView=true` means the Now Playing page shows the queue.

`update` is what **Settings > About** shows: `checking`, `checkFailed`, `upToDate`, `available(1.4.0)`, `downloading(1.4.0,42%)`, `verifying(1.4.0)`, `ready(1.4.0)`, `installing(1.4.0)` or `failed(1.4.0,<reason>)`, with the reason `download`, `untrusted`, `unpack` or `install`.

## Evidence

Everything lands in `build/verify/runs/<stamp>/evidence/` (gitignored), which `stop` keeps. `mentra-verify runs` lists the runs.

- `state.log`: every `state`, `expect`, `cmd` and `volume` step with its time and label, so the action and the resulting state sit side by side.
- `seeds.txt`: the preferences the run was launched with.
- `NAME.png` from `snapshot`, `NAME.txt` from `windows`, `hook-N.json`: each payload sent.
- `../logs/`: the copy's stdout and stderr, `probe.log` (every remote command the probe received), `codesign.log`.

Proof standards:

- Exercise the real path where one exists (probe, volume, hook, seeded preferences, launch) and name the path in the report. A behavior proven only through a debug stand-in is reported as "debug stand-in", never as the user path. `post` passes `force: true`, so it skips the user's overlay settings and Focus filtering.
- Capture the action and the resulting state: a `state` (or `expect`) before and after each action, and a `snapshot` of the result. Open each PNG and describe what it shows; don't assume it.
- Verify side effects next to the render: the event file gone from the run's `events/` folder, `weather.json` under the run's Caches, preferences with `defaults read app.mentra.Mentra.verify`, and the user's own inbox and preferences untouched.
- `snapshot` renders `IslandView` with `ImageRenderer`. It needs no screen-recording access and never includes the user's own island, which Mentra draws at the same spot. AppKit-backed controls, such as the output device menu, come out as a yellow box with a 🚫 sign; that is the renderer, not the app.
- `windows` proves the real window: its level, frame and display. `shot` captures its real pixels, but `screencapture` can open the macOS prompt "… is requesting to bypass the system private window picker and directly access your screen and audio", which only the user may answer. Ask the user first, then run it with `MENTRA_VERIFY_ALLOW_SCREENCAPTURE=1`.

## Cleanup

```bash
mentra-verify stop
```

It stops the probe and the release server by their recorded pids, puts back a volume `bump` that was not restored, sends SIGTERM to the recorded pid after checking it still runs this run's executable (SIGKILL after 5 s), and waits for the copy's helpers: the Now Playing bridge exits with Mentra, and the Focus `log stream` watcher within 2 s. It then unregisters the copy from LaunchServices, deletes the `app.mentra.Mentra.verify` domain and its plist, and removes the run's `app/`, `home/` and `release/`. It keeps `evidence/`, `logs/` and `run.env`, and lists the evidence it kept.

Run it after every run, failed ones included; `launch` refuses while a run is recorded. It never touches a process it did not start.

## Helpers

- `scripts/mentra-verify`: every command above; `mentra-verify help` lists them.
- `scripts/release-server.py`: serves a stand-in release on 127.0.0.1, used by `mentra-verify release`.
- `scripts/windows.swift`: window facts from `CGWindowListCopyWindowInfo`, used by `mentra-verify`. On its own: `swift .claude/skills/verify-mentra/scripts/windows.swift pid <pid>` or `swift .claude/skills/verify-mentra/scripts/windows.swift owner SecurityAgent`.
- Reused from the repository: `Tools/build.sh`, `Tools/mentra-debug.sh` (the debug channel), and `Tools/NowPlayingProbe/main.swift`, which `probe` compiles once into `build/verify/bin/`.

## Gotchas

- System state leaks into the copy. Media the user plays shows as `activity.nowPlaying` (for 30 s after a pause by default), Focus comes from the system log, and any volume change shows an overlay. Use `expect` to reach the state a recipe needs instead of assuming `idle`.
- The user's own Mentra draws its island at the same place and reacts to the same system inputs: it shows the probe's track and the volume bump too.
- While a run is up, the copy's island sits over the user's notch, and the user may be working. A real pointer over the notch hovers both islands, and a click anywhere outside an open island closes it, the copy's included. When a state shows `expanded=false` or `hovering=true` that no step caused, repeat the step and mention the interference in the report. Keep runs short, and `collapse` before `stop`.
- With the player shortcuts on, the copy's open Now Playing page holds keyboard focus (`keyFocus=true`), and the keys the user types go to its island until it closes. `launch` turns them off for that reason. A run that checks them launches with `--seed music.shortcutsEnabled -bool true` and collapses right after each step on the page.
- Evidence can show the user's own media: the title and artwork of whatever they played last appear on the Now Playing page. Ask before sharing evidence outside this Mac.
- `focus` can read `false` for the first seconds after launch, until Mentra has read the Focus history from the system log.
- The copy is a snapshot of the build at launch. After a rebuild, `stop` and `launch` again; `doctor` warns when they differ.
- The copy has its own code identity and no permissions: no Accessibility (the HUD runs in passive mode, so volume keys stay with macOS), no Camera, Location or Automation. Don't trigger flows that would ask for them.
- MusicKit is tied to the App ID `app.mentra.Mentra`, and the copy's keychain has no developer token, so Apple Music motion artwork cannot be verified with the copy.
- Without a seeded city, the weather page asks `ipapi.co` for the user's city from their IP address. Seed `weather.manualCity` (see [features/weather.md](features/weather.md)).

Last proven end to end on 2026-12-19, on macOS 27.3 with Xcode 27.3, beside a running Mentra 1.0.0 from `/Applications`: build, launch, doctor, the full Agents journey through the hook script, stop, and all evidence still present afterwards. The same day's runs also exercised every step of the island, overlay and weather recipes, and of the Now Playing recipes that came before the queue. `launch --first-launch` and `shot` were not exercised. On 2026-12-20, runs on the same Mac proved the queue, Up Next, quality, AutoMix and key focus steps of the Now Playing recipe. They showed the probe's queue, format and transition in `state`, `queue move`, `remove` and `play` reaching the probe, `queueview`, the close action leaving the queue and then the island, `keyFocus` turning true and false, and `key nextTrack` reaching the probe. They also showed the Up Next card on its own timer and through `upnext`, and the AutoMix and quality renders. A read of the user's paused Music gave `queue=7 abilities=play,remove,reorder quality=none transition=59.5-61.5/3`. Not exercised: a real pointer or key press, the right-click menus, the artwork click, the Nothing Playing button, and anything that needs Last.fm. On 2026-12-24, a run beside Mentra 1.3.0 proved every step of the updates recipe.
