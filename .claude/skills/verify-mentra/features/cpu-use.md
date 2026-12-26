# CPU use

Mentra runs all day, so what it costs while nobody looks at it matters to the user: it shows in Activity Monitor, in the fans and in the battery. The closed island costs next to nothing at rest, with music and with an agent at work. The open island costs a little, because its clock and progress bar move.

## Sub-features

- `cpu-idle` is the closed island with nothing to show.
- `cpu-agent` is the closed island while an agent works, with its breathing mark.
- `cpu-music` is the closed island while music plays, with its moving bars.
- `cpu-player` is the open Now Playing page while music plays.

## How to get to it (user POV)

- Open Activity Monitor and look for **Mentra** in the **CPU** tab.
- Leave the island closed while music plays or a Claude Code session runs.
- Rest the pointer on the notch, which keeps the page open for minutes.

## Driving it with mentra-verify

Preconditions:

- A run launched with `mentra-verify launch --seed music.source -string spotify`, so the user's own music does not reach the copy, and `mentra-verify doctor` exits 0.
- `mentra-verify expect idle 45` succeeds.

- **At rest (real cost).** Run `mentra-verify cpu 6 cpu-idle`. It prints `presentation=idle` with `cpu` under 0.2% and `instructions` near 0M/s.
- **An agent at work (real cost of a debug stand-in's state).** Run `mentra-verify cmd "agent working"`, `mentra-verify expect activity.agent 5` and `mentra-verify cpu 6 cpu-agent`. It prints about `cpu=0.5% instructions=7M/s`. Run `mentra-verify moves cpu-agent-moves left`, which prints `MOVES`: the mark still breathes. Run `mentra-verify cmd "agent end"` and `mentra-verify expect idle 5`.
- **Music (real path).** Run `mentra-verify cmd "pref music.source auto"`, `mentra-verify probe 90 --artwork`, `mentra-verify expect 'track="Mentra Probe Song"' 8` and `mentra-verify cpu 6 cpu-music`. It prints `cpu` under 0.2% and `instructions` near 0M/s, and the line ends in `playing=true track="Mentra Probe Song"`. Run `mentra-verify moves cpu-music-moves right`, which prints `MOVES`: the bars still bounce.
- **The open player.** With the probe still playing, run `mentra-verify cmd expand`, `mentra-verify cmd "page nowPlaying"`, `mentra-verify expect expanded.nowPlaying 5` and `mentra-verify cpu 6 cpu-player`. It prints about `cpu=2.3% instructions=16M/s`, and the line ends in `playing=true track="Mentra Probe Song"`. Run `mentra-verify cmd collapse`.

The numbers come from Debug builds on an Apple M4 on 2026-12-25. In 1.4.0, `cpu-agent` printed between 9% and 18% with 84 to 166M/s, which is the defect this recipe exists to catch. A state that costs several times its number here has lost the window server's animations, which `ARCHITECTURE.md` explains.

## Gotchas

- Compare `instructions`, not only `cpu`. The same work reads up to three times more `cpu` on a slow core than on a fast one.
- A Debug build costs more than a release. Report the numbers as a comparison between two Debug builds, never as what the user pays. For that, measure the user's own Mentra with `build/verify/bin/cpu "$(pgrep -x Mentra)" 20` while no copy runs. It only reads.
- `cpu` waits until 12 s after launch, because Mentra reads the Focus history first, which looks like 2% of idle use.
- `cpu` fails with `the island changed while measuring` when an overlay, a song or a click changes the island meanwhile, even for a moment. Repeat it.
- The copy decodes every report of the Mac's player, its cover included, even from an app it ignores. One report of a video with a 333 KB cover costs a Debug build 627M instructions, so a report during `cpu 6` adds about 100M/s. Repeat a high number before you trust it.
- The equalizer takes about 1% while it is on. The copy never turns it on, and the user's own Mentra may.
- Motion can be cheap and wrong. A frozen mark costs nothing, so a low number counts only together with `MOVES`. After a change to an animation, `film` it too.
