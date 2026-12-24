# Updates

Mentra looks for a new version on GitHub when it starts, every six hours after that, and each time Settings opens. When there is one, the menu bar menu shows an item such as **Update to Mentra 1.5.0…** and the **About** row in Settings shows a badge. In **Settings > About**, **Update** downloads the new version and checks its signature, and **Restart Now** replaces Mentra with it and opens it again. Mentra refuses a download that another developer signed, that changed after it was signed, or that holds another version than the release says.

## Sub-features

- `updates-check` finds the latest release on GitHub, and reports a check that failed.
- `updates-download` downloads the disk image with a progress bar, and **Cancel** stops it.
- `updates-refuse` installs nothing when the download is missing, damaged, signed by someone else or holds another version.
- `updates-install` replaces the app with the checked copy, quits Mentra and opens the new version.

## How to get to it (user POV)

- Open **Settings > About**. The box under the description says whether Mentra is up to date.
- Choose the item that starts with **Update to Mentra** in the menu bar menu, which opens **Settings > About**.
- Click **Update**, then **Restart Now**.

## Driving it with mentra-verify

Preconditions:

- A run launched with `mentra-verify launch --version 1.2.0`, so that every release after 1.2.0 is new to the copy. `mentra-verify doctor` exits 0.
- The Mac is online for the first two bullets. The others use only a server on this Mac.

- **Find the real release (real path).** Run `mentra-verify expect "update=available($(gh release view --repo httpepo/mentra --json tagName --jq '.tagName[1:]'))" 40`. The check that Mentra makes when it starts finds the latest release.
- **Refuse another app (real path, button through the debug stand-in).** Run `mentra-verify cmd "update download"`, then `mentra-verify expect "update=failed($(gh release view --repo httpepo/mentra --json tagName --jq '.tagName[1:]'),untrusted)" 120`. The published disk image passes the check of its own signature. The app inside does not meet the designated requirement of the copy, whose bundle ID and certificate are different. `codesign --verify --strict "$APP"` still accepts the copy, and its version is still 1.2.0.
- **Find a stand-in release (real path, local server).** Run `mentra-verify release 9.9.9 --seconds 8`, `mentra-verify cmd "update check"` and `mentra-verify expect "update=available(9.9.9)" 10`.
- **Check when Settings opens (real path, takes the focus).** Run `source build/verify/current/run.env` and `grep -c 'GET /latest.json' "$LOGS/release.log"`, then `open "$APP"`, which opens the Settings window of the running copy. The count goes up by one. It goes up again after a second `open "$APP"`.
- **Cancel (debug stand-in for the buttons).** Run `mentra-verify cmd "update download"` and `mentra-verify state updates-downloading` two seconds later. The state shows `update=downloading(9.9.9,<n>%)`. Run `mentra-verify cmd "update cancel"` and `mentra-verify expect "update=available(9.9.9)" 5`. No `mentra-update-` folder is left in `$TMPDIR`.
- **Refuse a broken release (real path, button through the debug stand-in).** For each kind in `missing`, `tampered`, `image-signer`, `app-signer` and `version`, run `mentra-verify release 9.9.9 --broken <kind>`, `mentra-verify cmd "update check"`, `mentra-verify expect "update=available(9.9.9)" 10` and `mentra-verify cmd "update download"`. Then `mentra-verify expect "update=failed(9.9.9,download)" 30` succeeds for `missing`, and `mentra-verify expect "update=failed(9.9.9,untrusted)" 30` for the others. The copy keeps its version.
- **Install and reopen (real path, buttons through the debug stand-in).** Run `mentra-verify release 9.9.9`, `mentra-verify cmd "update check"`, `mentra-verify cmd "update download"` and `mentra-verify expect "update=ready(9.9.9)" 30`. Then run `mentra-verify cmd "update restart"`. Within five seconds the copy's process is gone, `$APP` holds version 9.9.9, and `evidence/relaunched.txt` says `9.9.9 opened as <path of the copy>`, which the stand-in writes when macOS opens it. `mentra-verify stop` ends the run.

## Gotchas

- The stand-in release is not Mentra. It is an app of a few lines with the copy's bundle ID and certificate, which writes `relaunched.txt` and quits. The updater opens the new version with `open`, which drops the run's `HOME`, so a real Mentra there would read the user's own files.
- After **Install and reopen**, `state` and `doctor` fail because the copy is gone. Run it last.
- `update.feed`, the preference that points the copy at the local server, exists only in Debug builds.
- The copy is signed for development, so it can never install a published release. That Mentra installs a published release over a copy signed for release is not provable here. Check it when you publish: install the previous version, then update it from **Settings > About**.
- Not provable with this skill, because each one needs a person: clicking **Update**, **Cancel**, **Restart Now**, **Try Again**, **Download from GitHub** and the menu item.
