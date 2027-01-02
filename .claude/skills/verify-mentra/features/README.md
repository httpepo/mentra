# Mentra verification map

This folder is the maintained source for verifying what a Mentra user sees and does. Read this index, then use the matching feature file as the recipe. `mentra-verify` is `.claude/skills/verify-mentra/scripts/mentra-verify`. Start each shell command with `export PATH="$(git rev-parse --show-toplevel)/.claude/skills/verify-mentra/scripts:$PATH"` so the name resolves, and run it from the repository root, since the recipes use paths relative to it.

## Baseline preconditions

- A Debug build exists: `mentra-verify build` printed `BUILD SUCCEEDED`.
- One run is active, started with `mentra-verify launch` and the seeds the feature file names, and `mentra-verify doctor` exits 0.
- The island is at rest before a recipe starts: `mentra-verify expect idle 45`. If it stays at `activity.nowPlaying`, the user's own media is playing. For a recipe without music, launch again with `--seed music.source -string spotify`, which makes the copy ignore every app but Spotify. Otherwise report it instead of waiting longer.
- Never drive an instance this run did not start, and never the user's own Mentra.

## Driving conventions

- Start every recipe from the baseline. A recipe that needs other preferences says which `--seed` arguments its launch takes; stop and launch again to change them.
- Run each command literally. Keep quoted names, JSON and flags as written.
- Wait with `mentra-verify expect PRESENTATION SECONDS`, never with a fixed `sleep`.
- Give each `state`, `snapshot`, `shot`, `film`, `moves`, `cpu` and `windows` call a label that names the feature ID and the step, such as `agent-working-expanded`.
- End every recipe collapsed (`mentra-verify cmd collapse`) with the probe stopped and the volume restored, then `mentra-verify stop` when the run is done.

## Proof and skip reporting

- Name the path of every proof: real path (probe, volume bump, hook script, seeded preferences, launch) or debug stand-in (`post`, `expand`, `collapse`, `hover`, `page`, `agent`, `lockcard`, `queue`, `queueview`, `key`, `shuffle`, `repeat`, `upnext`, `transition`, `quality`, `update`, `calendar`, `clipboard`, `drag`, `drop`, `settings`, `pref`).
- Capture the action and the resulting state: the `state.log` line before and after, plus a picture of the result: a `shot`, or a `snapshot` where the renderer is enough. Prove a change of size, page or content with a `film`, and a mark that moves by itself with `moves`. Open each PNG and say what it shows, `CLEAN` or not.
- Pair every visible result with its side effect when the feature has one: files consumed or written in the run's home, preferences in `app.mentra.Mentra.verify`.
- Record the feature ID and entry point with each artifact.
- Report an entry point you could not drive with the command you would need and the missing precondition, such as "hover with the pointer: needs an Accessibility-enabled driver". Never report it as verified through a different path.
- A system dialog during a run fails the run: report what it asks and which step raised it, and don't answer it.

## Feature entry contract

Each feature file starts with an H1 title and one paragraph describing what the user sees. It then has exactly four H2 sections, in this order:

1. `Sub-features`: short IDs, one line each.
2. `How to get to it (user POV)`: every way a user reaches it.
3. `Driving it with mentra-verify`: starts with `Preconditions:`, then labeled bullets that pair each user action with exact commands and the observable result.
4. `Gotchas`: traps that waste or invalidate a run.

Name only user paths, stable handles (presentation IDs, on-screen text, file paths, preference keys), required state, commands and observable proof. Keep implementation detail out unless a gotcha needs it.

## Features

- [Island presentation and pages](./island.md): the closed island, its window, opening and closing it, how it moves, its edge, pages and the header badge.
- [Overlays](./overlays.md): volume, brightness, battery, AirPods and Focus overlays, their timeout, and the real volume path.
- [Now Playing](./now-playing.md): the music island and the Now Playing page, driven by the fake probe track, with its queue, the Up Next card, the quality badge, the AutoMix animation and the player's keyboard focus.
- [Agents](./agents.md): Claude Code sessions through Mentra's own hook script, from prompt to session end.
- [Calendar](./calendar.md): the day and the month from a sample calendar, an event's details, the event in the closed island, typed events and reminders.
- [Weather](./weather.md): the weather page for a seeded city, the forecast cache, units and layout.
- [Shelf and AirDrop](./shelf.md): the drop zones that open when files are dragged to the notch, the Shelf page, and AirDrop.
- [Clipboard](./clipboard.md): what the user copied, on a pasteboard of the copy's own: recording, skipping secrets, the page, and the encrypted files.
- [Updates](./updates.md): finding a new version of Mentra, refusing a bad download, and installing a good one.
- [Settings window](./settings.md): opening and closing it, its panes, and the red outline and size of the notch.
- [CPU use](./cpu-use.md): what Mentra costs at rest, with music, with an agent at work, and with the island open.

## Not mapped yet

- **Menu bar menu and the right-click menus of the island, the player's left buttons and the queue's rows.** Clicks only.
- **Last.fm.** It needs the user's own credentials and an approval in the browser.
- **Lock screen card.** `mentra-verify cmd "lockcard on"` puts the card in an ordinary window where it would sit, behind the desktop picture like the rest of the copy. `mentra-verify windows` lists it as `role=card`, and no command captures its pixels, so a person has to look at it in a copy launched with `--visible`. The real lock screen needs the Mac locked, which a run must never do.
- **Face Unlock and Equalizer.** Not verifiable with this skill: they need the camera, the user's keychain or system audio recording.
