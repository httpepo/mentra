# Clipboard

The Clipboard page lists what the user copied in other apps, newest first, with the pinned copies on top. A click pastes a copy into the app in front. Mentra skips what password apps copy, and keeps the rest in encrypted files. The history is off until the user turns it on.

## Sub-features

- `clipboard-record` records text, links, images and files, each with the app it came from. The same words copied again are one copy, in front.
- `clipboard-skip` leaves out copies with a mark for secrets, copies that expire, such as those of Apple's Passwords and of private browser windows, copies made in a password app or in a Chrome extension, copies from an iPhone, blank text and copies of more than 50 MB.
- `clipboard-wipe` forgets a copy when its app wipes the clipboard, unless the copy is pinned.
- `clipboard-page` shows the pinned and the recent copies. The page exists only while the history is on and not empty.
- `clipboard-use` puts a clicked copy back on the clipboard, pastes it when Mentra has Accessibility access, and closes the island. Without the access, the row says `Copied`.
- `clipboard-row` pins and removes a copy with the buttons that appear under the pointer or with a right-click, opens a link, shows a file in Finder, and lets the user drag a copy out.
- `clipboard-clear` removes all but the pinned copies, after a second click on **Clear**.
- `clipboard-vault` keeps the copies over a restart, in files that hold no plain text.
- `clipboard-settings` turns the history on, chooses how many copies to keep, and deletes them all.

## How to get to it (user POV)

- Turn on **Keep What You Copy** under **Settings > Clipboard**, then copy something in any app.
- Open the island and swipe to the Clipboard page, or click its page dot.
- On the page, click, right-click or drag a copy, point at it, or click **Clear**.

## Driving it with mentra-verify

Preconditions:

- A run launched with `mentra-verify launch --seed clipboard.enabled -bool true --seed weather.pageEnabled -bool false --seed calendar.pageEnabled -bool false --seed music.source -string spotify`. `mentra-verify doctor` exits 0.
- `mentra-verify expect idle 45` succeeds.
- The copy watches a pasteboard of its own and keeps its key in memory. It never sees the user's clipboard or keychain, and never presses a key. `clipboard copy` writes to that pasteboard as another app would, and `clipboard front` names the app in front.

- **Record (real path from the pasteboard on).** Run `mentra-verify cmd "clipboard front com.apple.Safari"`, `mentra-verify cmd "clipboard copy link https://www.apple.com/mac/"` and `mentra-verify expect clips=1 5`. Run `mentra-verify cmd "clipboard copy image"` and `mentra-verify expect clips=2 5`. Run `mentra-verify cmd "clipboard front com.apple.Notes"`, `mentra-verify cmd "clipboard copy rich Rua das Flores, 120"` and `mentra-verify expect clips=3 5`. Run `mentra-verify cmd "clipboard copy text Rua das Flores, 120"`, wait a second, and run `mentra-verify state clipboard-record-again`. The state still reads `clips=3`.
- **Skip.** Run `mentra-verify cmd "clipboard copy secret hunter2"`, wait a second, and run `mentra-verify state clipboard-skip-marked`. The state reads `clips=3` and `board="hunter2"`. Do the same with `clipboard copy phone from my iPhone`. Run `mentra-verify cmd "clipboard front com.1password.1password"`, `mentra-verify cmd "clipboard copy text no mark"`, wait a second, and run `mentra-verify state clipboard-skip-app`. The state reads `clips=3`.
- **Wipe.** Run `mentra-verify cmd "clipboard front com.apple.Safari"`, `mentra-verify cmd "clipboard copy text an unmarked password"`, `mentra-verify expect clips=4 5`, `mentra-verify cmd "clipboard copy wipe"` and `mentra-verify expect clips=3 8`. The copy goes after about five seconds.
- **Page (debug stand-in for the pointer).** Run `mentra-verify cmd "clipboard pin 2"`, `mentra-verify cmd expand`, `mentra-verify cmd "page clipboard"`, `mentra-verify expect expanded.clipboard 5` and `mentra-verify shot clipboard-page`. The state reads `clips=2 pins=1`. The picture shows the image with `1920 × 1080` and a pin on top, then the address in Notes, then `apple.com/mac` with the icon of Safari, and below them `3 copies` and **Clear**.
- **Motion (debug stand-in for the pointer, real pixels).** With the page open, run `mentra-verify film clipboard-motion-away "page nowPlaying"`, `mentra-verify film clipboard-motion-page "page clipboard"`, `mentra-verify film clipboard-motion-close collapse` and `mentra-verify film clipboard-motion-open expand`. Each prints `CLEAN`.
- **Use (real path in the service, without the key press).** Run `mentra-verify cmd "clipboard copy 3"` and `mentra-verify state clipboard-use`. The state reads `board="https://www.apple.com/mac/"`, and the link is now the first recent copy.
- **Files at rest.** Run `source build/verify/current/run.env && ls "$HOME_DIR/Library/Application Support/app.mentra.Mentra.verify/clipboard" && grep -rl "apple.com" "$HOME_DIR/Library/Application Support/app.mentra.Mentra.verify/clipboard"`. The folder carries the bundle ID of the copy. It holds `index` and one file for each copy, and `grep` finds nothing.
- **Clear and remove (debug stand-in for the clicks).** Run `mentra-verify cmd "clipboard clear"` and `mentra-verify state clipboard-clear`. The state reads `clips=0 pins=1`. Run `mentra-verify cmd "clipboard remove 1"` and `mentra-verify expect expanded.nowPlaying 5`, because the page leaves with the last copy.
- **Settings.** Run `mentra-verify cmd "settings clipboard"`, wait a second, and run `mentra-verify shot clipboard-settings settings`. The picture shows **Keep What You Copy**, **Copies to Keep** with `50`, **Copies Kept** with `0`, **Paste from Other Apps** with `Allowed`, and **System & App Protection Override** with `Not Allowed`, or **Accessibility** before macOS 27.3.
- **Off.** Run `mentra-verify cmd "clipboard copy text one more"`, `mentra-verify expect clips=1 5`, `mentra-verify cmd "pref clipboard.enabled false"` and `mentra-verify cmd "clipboard copy text copied while off"`. Wait a second and run `mentra-verify cmd "pref clipboard.enabled true"`. Wait another second and run `mentra-verify state clipboard-off`. The state still reads `clips=1`.

## Gotchas

- `Tools/test-clipboard.sh` checks the board, the history, the vault and the paste key without the app, in under 20 seconds. Run it first after a change in `Mentra/Features/Clipboard`.
- The board reads a copy 0.1 to 0.8 s after it was made. Two `clipboard copy` commands within a second can leave only the second copy.
- `clipboard copy N`, with a number, is the user's own **Copy** of row N. `clipboard copy text N` is a copy made in another app.
- The rows count from the top, pinned copies first.
- `snapshot` shows an empty list as soon as the page scrolls, which is with five copies or more. That is `ImageRenderer`, not the app. `shot` shows the real one.
- Not provable with this skill: the key press that pastes, the key in the login keychain, macOS's own question before an app reads the clipboard, and anything that needs a pointer, such as the buttons of a row, the right-click menu and a drag.
