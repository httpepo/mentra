# Agents

With **Claude Code** turned on under **Settings > Agents**, Claude Code runs Mentra's hook script for every hook event, and Mentra follows each session. The closed island shows a session at work, an approval request outranks music, and the Agents page lists each session by its name with what it is doing now, its time, and whether it needs the user or is done.

## Sub-features

- `agent-inbox` installs the hook script and records Mentra's pid in Mentra's Application Support folder when Claude Code is on. The script drops each event into `events/`, and Mentra reads and deletes it.
- `agent-working` turns a prompt or a tool call into the compact island (`activity.agent`) and a row reading `Thinking` or the tool's action, such as `Editing IslandView.swift`.
- `agent-name` shows the name that the session has in Claude. Without one the row shows the folder of the project, never the random folder of a worktree.
- `agent-needs-you` shows a permission request as an orange hand and the request in orange.
- `agent-done` shows a finished turn as a green check, `Done` and the turn's length.
- `agent-end` drops the session when it ends, and the Agents page with it once no session is listed.
- `agent-toggle` adds or removes Mentra's hook in `~/.claude/settings.json` and keeps the original as `settings.json.mentra-backup`.
- `agent-bring-to-front` activates the session's terminal app when the user clicks its row.

## How to get to it (user POV)

- Under **Settings > Agents**, turn on **Claude Code**.
- Work in Claude Code in a terminal: the notch shows the session while it works and when it needs approval.
- Hover over the notch to open the island. It opens on the Agents page while an agent leads, and you can swipe to it otherwise.
- Click a session row to bring its terminal forward.

## Driving it with mentra-verify

Preconditions:

- A run launched with `mentra-verify launch --seed agent.claudeCode -bool true`, which is the state the toggle leaves behind.
- `mentra-verify doctor` exits 0 and prints `the copy's agent inbox is in the run's home` and `the user's agent inbox is untouched`.
- `mentra-verify expect idle 45` succeeds.
- These five payloads saved as files, exactly as Claude Code sends them, one JSON object per file (`1-prompt.json` to `5-end.json`):

```json
{"session_id":"verify-agent-1","hook_event_name":"UserPromptSubmit","cwd":"/tmp/verify-project","prompt":"Fix the build"}
{"session_id":"verify-agent-1","hook_event_name":"PreToolUse","cwd":"/tmp/verify-project","tool_name":"Edit","tool_input":{"file_path":"/tmp/verify-project/IslandView.swift"}}
{"session_id":"verify-agent-1","hook_event_name":"Notification","cwd":"/tmp/verify-project","message":"Claude needs your permission to use Bash","notification_type":"permission_prompt"}
{"session_id":"verify-agent-1","hook_event_name":"Stop","cwd":"/tmp/verify-project"}
{"session_id":"verify-agent-1","hook_event_name":"SessionEnd","cwd":"/tmp/verify-project","reason":"exit"}
```

- **Inbox installed.** Source the run's paths with `source build/verify/current/run.env`, then run `ls "$HOME_DIR/Library/Application Support/Mentra/agent"`. It lists `events`, `mentra-agent-hook.sh` and `mentra.pid`, and `cat "$HOME_DIR/Library/Application Support/Mentra/agent/mentra.pid"` prints the run's pid.
- **Prompt submitted (real path).** Run `mentra-verify hook 1-prompt.json`, `mentra-verify expect activity.agent 5` and `mentra-verify snapshot agent-working-compact`. The hook prints `delivered …; Mentra read and deleted the event file`. The render shows the compact island with an orange sparkle on the left and the elapsed time, such as `0:01`, on the right. Run `mentra-verify moves agent-working-moves left`, which prints `MOVES`: the sparkle breathes.
- **Tool in use.** Run `mentra-verify hook 2-edit.json`, `mentra-verify cmd expand`, `mentra-verify expect expanded.agent 5` and `mentra-verify snapshot agent-working`. The island opens on the Agents page by itself, and the header shows four dots with the fourth one lit. The row reads `verify-project` over `Editing IslandView.swift`, with an orange sparkle and the elapsed time.
- **Needs approval.** Run `mentra-verify hook 3-permission.json` and `mentra-verify snapshot agent-needs-you`. The row shows an orange hand and `Claude needs your permission to use Bash` in orange.
- **Turn done.** Run `mentra-verify hook 4-stop.json` and `mentra-verify snapshot agent-done`. The row shows a green check, `Done`, and the turn's length, such as `13s`.
- **Session ends.** Run `mentra-verify hook 5-end.json` and `mentra-verify state agent-end`. The state reads `presentation=expanded.nowPlaying`, because the Agents page went away with the last session. Then run `mentra-verify cmd collapse`.
- **Isolation.** Run `cat "$HOME/Library/Application Support/Mentra/agent/mentra.pid"`. It prints the user's Mentra pid, never the run's. `ls "$HOME_DIR/.claude"` fails, because the toggle never ran.
- **Session name (real path, with a stand-in for Claude Code's list).** Run `mkdir -p "$HOME_DIR/.claude/sessions"`. Save `{"sessionId":"verify-agent-2","name":"Fix the login page","nameSource":"user"}` there as `1.json`. Then send a `UserPromptSubmit` payload for `verify-agent-2` with the `cwd` `/tmp/shop/.claude/worktrees/epic-mclaren-070985`. The row reads `Fix the login page`. Change the name in the file, and the row follows within 10 seconds. A session that is not in the list, or has the source `derived`, reads `shop`.
- **Debug stand-in.** `mentra-verify cmd "agent working"`, then `needsYou`, `done` and `end`, drive a built-in sample session in the folder `Mentra` without the hook script. Use it only when the hook path is not under test, and report it as a stand-in.

## Gotchas

- `Tools/test-agents.sh` checks the names with the real hook script and without the app, in about five seconds. Run it first after a change in `Mentra/Features/Agent`.
- `hook` needs the `agent.claudeCode` seed. Without it there is no script and no pid file, and the script delivers nothing.
- The island stays open from **Tool in use** to **Session ends**. In a copy launched with `--visible`, a click anywhere outside it during that time closes it, so **Session ends** then reads `idle` instead of `expanded.nowPlaying`. Run `mentra-verify cmd expand` and repeat the step, and report the interference.
- `agent-toggle` and `agent-bring-to-front` need clicks. With the run's HOME, the toggle would write `<run>/home/.claude/settings.json`. Never turn Claude Code on or off in the user's own Mentra.
- The hook posts the Darwin notification `app.mentra.agent`. The user's own Mentra receives it as well, and drains its own inbox, which this run never writes to.
- The user's own Claude Code sessions, this one included, write to the user's inbox and never reach the copy.
- Mentra deletes events older than 15 minutes unread, and finished sessions stay listed for 10 minutes (`agent.showFinished`, on by default).
- The event names the terminal app from `MENTRA_VERIFY_TERMINAL` (default `com.apple.Terminal`); clicking the row would bring that app forward.
