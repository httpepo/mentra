# Shelf and AirDrop

Dragging files from Finder to the notch opens the island into two drop zones, **Shelf** on the left and **AirDrop** on the right, with the zone under the pointer lit. Files dropped on Shelf appear on the Shelf page of the open island, newest first, where the user opens them, drags them out, shows them in Finder, sends them with AirDrop or removes them. Files dropped on AirDrop open the system AirDrop window. The shelf keeps references to the files in memory, follows a file that is moved or renamed, and empties when Mentra quits.

## Sub-features

- `shelf-drop-zones` opens the island into the Shelf and AirDrop zones while a file drag from another app is over the island's shape, and lights the zone under the pointer.
- `shelf-hover` keeps hover from opening a page under the zones, and closes the zones when hover ends.
- `shelf-keep` puts dropped files at the front of the shelf in drop order, skips files already on it, and opens the island on the Shelf page.
- `shelf-page` lists the files as tiles, with the file count, an **AirDrop** button and a **Clear** button. The page exists only while the shelf holds files.
- `shelf-refresh` follows a moved or renamed file and drops a deleted one each time the Shelf page appears.
- `shelf-tile` opens a file on click, drags it out, removes it with the button that appears on hover, and offers **Open**, **Show in Finder**, **AirDrop** and **Remove from Shelf** on right-click.
- `shelf-airdrop` hands dropped or shelved files to the system AirDrop window.
- `shelf-setting` turns the drop zones off with **Accept Files Dragged to the Notch** under **Settings > Shelf**, which also shows the file count and **Clear Shelf**.

## How to get to it (user POV)

- Drag one or more files from Finder to the notch, then drop them on **Shelf** or on **AirDrop**.
- Open the island and swipe to the Shelf page, or click its page dot.
- Under **Settings > Shelf**, turn **Accept Files Dragged to the Notch** on or off, or choose **Clear Shelf**.

## Driving it with mentra-verify

Preconditions:

- A run launched with `mentra-verify launch --seed weather.pageEnabled -bool false --seed calendar.pageEnabled -bool false`, which keeps the pages to Now Playing and Shelf and skips the weather lookup. `mentra-verify doctor` exits 0.
- `mentra-verify expect idle 45` succeeds.
- Test files inside the run, never in Downloads, Desktop or Documents:

```bash
source build/verify/current/run.env && F="$RUN/files" && mkdir -p "$F" && print notes > "$F/Meeting notes.txt" && print report > "$F/A very long report name that has to wrap onto two lines.pdf" && cp "$(ls Mentra/Assets.xcassets/AppIcon.appiconset/*.png | head -1)" "$F/Icon.png"
```

- **Drop zones (debug stand-in).** Run `mentra-verify cmd "drag shelf"`, `mentra-verify expect dropping 5` and `mentra-verify snapshot shelf-drop-zones-shelf`. The render shows two cards side by side under the notch: **Shelf** with `Keep files here`, and **AirDrop** with `Send to a nearby device`. The Shelf card has a fill and a solid border, and the AirDrop card has a dashed border. Run `mentra-verify cmd "drag airDrop"` and `mentra-verify snapshot shelf-drop-zones-airdrop`. The highlight moves to AirDrop, and the state stays `dropping`. Run `mentra-verify cmd "drag end"` and `mentra-verify expect idle 5`.
- **Hover under the zones (debug stand-in).** Run `mentra-verify cmd "drag shelf"`, `mentra-verify cmd "hover on"`, wait half a second, and run `mentra-verify state shelf-hover`. The state reads `presentation=dropping expanded=false hovering=true`. Run `mentra-verify cmd "hover off"` and `mentra-verify expect idle 5`.
- **Keep files (debug stand-in).** Run `mentra-verify cmd "drop shelf $F/Meeting notes.txt|$F/Icon.png|$F/A very long report name that has to wrap onto two lines.pdf"`, `mentra-verify expect expanded.shelf 5`, `mentra-verify state shelf-keep` and `mentra-verify snapshot shelf-page`. The state ends in `shelf=3`. The render shows the header `Shelf`, the three files in drop order, the long name truncated in the middle over two lines, `3 files`, and the **AirDrop** and **Clear** buttons.
- **Duplicate (debug stand-in).** Run `mentra-verify cmd "drop shelf $F/Icon.png"` and `mentra-verify state shelf-keep-duplicate`. The state still ends in `shelf=3`.
- **Moved and deleted files (real path for the refresh).** Run `mkdir -p "$F/moved" && mv "$F/Meeting notes.txt" "$F/moved/Renamed notes.txt" && rm "$F/Icon.png"`. Then run `mentra-verify cmd collapse`, `mentra-verify expect idle 5`, `mentra-verify cmd expand` and `mentra-verify expect expanded.shelf 5`. Repeat `mentra-verify state shelf-refresh` until it ends in `shelf=2`, which takes under a second. Then run `mentra-verify snapshot shelf-refresh`. The render shows `Renamed notes.txt` and the PDF.
- **Clear (debug stand-in).** Run `mentra-verify cmd "shelf clear"` and `mentra-verify state shelf-clear`. The state reads `presentation=expanded.nowPlaying` and ends in `shelf=0`, because the Shelf page leaves with the last file.

## Gotchas

- `drag` and `drop` call the `IslandModel` methods that `IslandHostingView` calls for a real drag, but they skip AppKit's drag routing, the window's mouse passthrough, the shape test and the drag pasteboard. Report `shelf-drop-zones`, `shelf-hover` and `shelf-keep` as proven through the debug stand-in.
- The refresh runs when SwiftUI shows the page in the real window, which can come a few hundred milliseconds after `expect` reports `expanded.shelf`. Read `state` until the count changes, and take the snapshot after.
- `snapshot` draws each tile with the file's Finder icon. QuickLook thumbnails load after a tile appears in the real window, and `ImageRenderer` never waits for them.
- `drop airDrop` and the **AirDrop** button open the system AirDrop window, which can list nearby people. Run them only with the user's consent, and never click in that window.
- The shelf is in memory, so each run starts with an empty shelf.
- Not provable with this skill, because each one needs a person: a real drag from Finder, dragging a file out of the shelf, the AirDrop window, and the tile's hover button and right-click menu.
- `mentra-verify shot NAME` shows the QuickLook thumbnails about a second after the page opens. `mentra-verify cmd "settings shelf"` and `mentra-verify shot NAME settings` show the **Settings > Shelf** pane.
