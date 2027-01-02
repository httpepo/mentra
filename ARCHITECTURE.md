# How Mentra works

This page explains the design of Mentra's core and the reasons behind it. For building and running the app, see [README.md](README.md).

## One window per screen, never resized

Each chosen screen gets one `IslandPanel` (`Mentra/Island/IslandPanel.swift`). It is a borderless, non-activating `NSPanel` at window level `mainMenu + 3`, which puts it above the menu bar and below pop-up menus. The panel has a fixed size, big enough for the expanded island and its overshoot as it opens, and is pinned to the top center of the screen. SwiftUI animates the island inside it. Resizing a window frame on every animation step stutters, and animating a shape inside a fixed window does not. Mentra is never the app in front, and AppKit shows the help tags of an app behind only in windows that ask for it, so the panel sets `allowsToolTipsWhenApplicationIsInactive`.

A fixed transparent window would swallow clicks meant for the menu bar under it. So `IslandWindowController` watches the pointer with global and local `NSEvent` monitors and sets `ignoresMouseEvents` to `true` whenever the pointer is outside the island's current shape. Hover detection and file drops read the same rectangle, `IslandModel.interactiveRect(on:)`, so "hovered", "clickable" and "droppable" can never disagree.

A global `mouseMoved` monitor gets every move of the pointer anywhere on the Mac, and a fast mouse makes 400 of them a second. Receiving them took 5% of a core, while the island needs none of them unless the pointer is over its panel. So that monitor starts when the pointer enters the panel. A tracking area on `IslandHostingView` reports the entry, even while the window ignores the mouse. The monitor also starts when a drag hovers the island from a display arranged above. `interactiveRect(on:)` reaches a few points past the top of the screen, where the panel cannot report anything. `pointerMoved` stops the monitor at the first move outside both the panel and that rectangle, after it has noted that the pointer left. Hiding the island in full screen stops it too, and ends the hover in the same step, because a hidden panel handles no move. Nothing else may stop it, or the island would stay open under a pointer that is gone. The island ignores the report of an exit, because AppKit also sends it in the middle of a drag, and a song or a file dragged out of the island must leave it open. The monitor for `leftMouseDragged` still runs all the time, because a file dragged to the notch has to reach the island. A drag anywhere on the screen therefore costs what it did before.

## The island belongs to no desktop

macOS puts every window on one or more Spaces, which are the desktops and the apps in full screen. A window with `.canJoinAllSpaces` belongs to each of them. While you move to another Space, the window server draws that window together with the Space that comes in. The island therefore vanished for the first half of the move and slid back to the notch in the second half. `.stationary` does not help, because it covers only Mission Control.

So `IslandWindowController` moves the panel into `PrivateSpace.island` (`Mentra/Core/PrivateSpace.swift`), a Space that Mentra creates in the window server. That Space always shows, and a move between desktops leaves it alone. The Dock and Control Center keep their own windows in Spaces of the same kind.

The Space has absolute level 0, like the desktops. The window server sorts the windows of all Spaces at one level by their window level, so the island is still above the menu bar and below pop-up menus. At level 1 the island covered pop-up menus too, which would have hidden its own right-click menu and help tags.

Mission Control lifts an app in full screen to level 1 while it moves that app, and as long as the fingers rest on the trackpad. The app then covered the island. So `MissionControlLift` (`Mentra/Island/MissionControlLift.swift`) lifts the island's Space to level 1 for that time. AppKit posts `NSApplicationDidChangeSafeVisibleFrameNotification` 11 to 47 ms before macOS lifts the app, so the island goes first and never disappears. Four times a second, `MissionControlLift` looks whether a desktop is still lifted, and brings the island down when none is. It leaves the island where it is while one of Mentra's menus is open.

An app that enters or leaves full screen still covers the closed island for a few frames of its zoom. AppKit posts nothing before that.

The panel keeps `.canJoinAllSpaces` for a macOS without these private functions. There `attach` returns false, and the island is on every desktop but slides with them.

## The island shows one derived presentation

`IslandModel` stores only the user's intent: whether the pointer hovers, whether the island is expanded, which page is selected, whether the music page shows the queue, which day and side the Calendar page shows, and which drop zone a file drag is over. What the island shows is computed in `IslandModel.presentation`:

1. The drop zones, while files are dragged over the island.
2. Otherwise expanded, if the user opened it.
3. Otherwise the current overlay, if one is showing.
4. Otherwise the primary live activity, if any.
5. Otherwise idle, which matches the hardware notch.

Each presentation maps to one `IslandSize`, and `NotchMetrics` turns a size into points for the current screen. No flag such as `isShowingOverlay` exists to fall out of sync with the others.

When the presentation changes, `IslandContent` swaps its content inside a `ZStack` that stays, never at its own root. A transition at the root belongs to the container outside, together with every modifier applied there. SwiftUI then makes a new clip for each page, already at its final size, and moves the page that leaves behind the black shape. For about 150 ms the page showed outside the island, until the shape caught up with it.

While the island is expanded, overlays show as a small badge in its header instead of collapsing the panel. Pressing a volume key while reading the weather page does not close it.

## The window server plays the animations that never end

The compact island can stay up all day, with bars that bounce while music plays or a mark that breathes while an agent works. SwiftUI animates inside Mentra. Every frame lays out and commits the whole island, 120 times a second on the display of a MacBook Pro. One moving mark took 10% of a core that way.

`View.loopedByWindowServer(_:)` (`Mentra/Island/WindowServerLoop.swift`) hands the animation over instead. It draws the view once, puts that picture in a `CALayer`, and adds one keyframe animation to the layer for each `LayerLoop`. From then on the window server moves the mark and Mentra sleeps. A loop starts and ends at the look of the still view, so it has no seam. VoiceOver reads the still view, so a mark that says nothing, such as the level bars, needs `.accessibilityHidden(true)`. The pointer passes through the picture, so a mark with a help tag needs a `.contentShape`. When the loops change, the layer first settles from what shows to the new still view, so a pause never makes the bars jump.

- Every animation on the layer needs a key. When one without a key replaces another, the window server leaves the layer still. `CALayer.presentation()` hides the problem, because Mentra computes it without asking the window server.
- `ImageRenderer` cannot draw AppKit views. The Debug snapshot sets `isDrawnByImageRenderer`, and a looped view then draws itself still in SwiftUI.

A slower `TimelineView` saves little. SwiftUI wakes for every frame of the display while a view updates every 0.25 seconds or more often. Above 0.25 seconds it waits on a timer, which takes a tenth of the CPU time. The lock-screen card therefore updates every third of a second, so that the seconds of its clock also change evenly. The open player needs more updates than that for its progress bar and its lyrics, and it can stay open for minutes under a resting pointer. So `SongClock` changes a piece of SwiftUI state 10 times a second instead. SwiftUI draws each change once and sleeps until the next. The ticks fall at fixed times, which keeps the seconds of the player's clock even.

## Overlays and live activities

An overlay (`Mentra/Core/Overlay.swift`) is a transient event such as a volume change or AirPods connecting. Every monitor posts to the one `OverlayCenter`. A newer overlay replaces the current one and restarts its timer, so holding a volume key keeps a single overlay alive and updates it in place. Each overlay payload type lives in its feature's folder. The `Overlay` enum only names them.

A live activity (`Mentra/Core/LiveActivity.swift`) is ongoing work, such as music playing or a coding agent running. Each feature reports an `ActivityCandidate` with an urgency (`ambient` or `attention`) and the time it last changed. `LiveActivity.primary(among:)` picks the one the compact island shows.

## The Up Next card ends at the handover

`NowPlayingService` posts the Up Next card 10 s before the song that shows hands over to the first song in its queue. The handover is the start of the song's transition into the next one when the app reports one, and the end of the song otherwise (`Track.handoverTime`). Every update plans the post again, so a pause, a seek, or a change of song, source or queue replaces the pending one. A new song or a pause also takes down a card that shows, through `OverlayCenter.dismiss(.upNext)`, which leaves other kinds alone.

An overlay stays for its kind's duration, 10 s for this one. A card posted late, as after a seek into the last 10 s, would then outlast the handover and preview a song that already plays. So a payload can say when its event ends (`OverlayPayload.endsAt`), and `Overlay.lifetime(postedAt:)` keeps the overlay until its duration runs out or its event ends, whichever comes first. The service posts only while at least 3 s are left, because a shorter card would leave before anyone could read it. The same check drops a post that wakes after the handover, as when the Mac slept meanwhile. That post would leave at once and still count as the song's card, because the service remembers the last song it previewed and gives each song one card.

## Files dropped on the island

A file dragged from another app reaches the island through the same mouse passthrough as hover. `pointerMoved` runs on global `leftMouseDragged` events as well as `mouseMoved`, so while a drag is over the island's shape, the window stops ignoring the mouse and AppKit routes the drag to it.

`IslandHostingView` is the drop target. It takes a drag only while the pointer is inside `IslandModel.interactiveRect(on:)`. The window is wider and taller than the open island, and without that test a drop on the transparent margin would land in Mentra instead of the window underneath. The view also refuses a drag that Mentra started itself, which has a `draggingSource`, so a file dragged out of the Shelf page leaves the page in place.

For a drag it accepts, the view reports the zone under the pointer to `IslandModel.dropZone`. The left half of the island is Shelf, and the right half is AirDrop. `performDragOperation` reads the file URLs from the drag pasteboard and hands them to the model in the same call, so the island goes from the drop zones to the Shelf page, or closes for AirDrop, in one step. When hover ends, the model clears the zone too, because a drag that left the island's rectangle is over nothing.

The drop target is AppKit code rather than SwiftUI's `onDrop`. `ImageRenderer` draws `onDrop` as a yellow placeholder, which marked every Debug snapshot. `onDrop` also delivers `NSItemProvider`s that load asynchronously, which left a gap between a drop and its result.

The shelf keeps its files in memory only. Each item holds a bookmark, so it follows a file that is moved or renamed while Mentra runs. Saving the shelf would mean resolving those files again at launch. For files in Downloads, Desktop or Documents, macOS can then ask for folder access with nothing on screen to explain why.

## The island takes keyboard focus without activating Mentra

The player's shortcuts need a key window. The island panel is non-activating, so it can become key without bringing Mentra to the front, but it cannot give keyboard focus back without leaving the screen. So each `IslandWindowController` owns a second `IslandPanel`, the key sink: 1 pt, clear and ignoring the mouse. While the presentation is `expanded(.nowPlaying)` and the shortcuts are on, the controller orders the sink in and makes it key. Otherwise it orders the sink out, which hands keyboard focus back to the app in front. That app stays the active app throughout, and Mentra is never activated. The controller follows `IslandModel.presentation` with `withObservationTracking`, so no stored flag can disagree with what the island shows.

A local key monitor reads the keys pressed while the sink or the island panel is key, and runs the action bound to each one. It consumes every such key, handled or not, so a key equivalent such as Command-Q never reaches Mentra's menu while the player is open. Only the volume actions repeat while a key is held.

The form for a new event on the Calendar page has a text field, and a text field works only in the key window. So while `IslandModel.isTakingText` is true, the controller makes the island panel itself key. Handing focus back then takes one more step. When a key window leaves the screen, AppKit gives the focus back to the window that had it before, if that window accepts. So an island accepts it only while its own form is open (`IslandPanel.acceptsKey`). In tests without that rule, the island kept the keyboard after its form closed, and with an island on each of two displays, a closed island took the keyboard when the player closed on the other display.

The text field is an AppKit one that takes the focus as it enters the window (`EventTextField`). SwiftUI's `@FocusState` worked only for the first form. Once the island had given the keyboard back, SwiftUI no longer asked for the focus, and the keys went nowhere. The field reports the text that an input method has not committed yet, such as the last syllable of a Korean word or a pending accent. AppKit's own change notice leaves that text out, so a redraw of the form cut it off, and Return added the event without it. While the form is open, the keys go to the text field, except Esc and the Command shortcuts that do not edit text. A key pressed before the field has focus goes nowhere, because AppKit would offer it to the shortcuts of Mentra's menu. Tab, Space and Return do pass, for people who move through controls with the keyboard. The island also stays open when the pointer leaves it, and closes when another window takes the keyboard. It keeps the typed text for the next time, and the day that the user last chose for it, unless that day has passed.

## The calendar is read off the main thread

EventKit's calls wait for an answer from a system service, so on the main thread a slow answer would freeze the island. Even the question whether Mentra has access took up to 149 ms while it had none, so `Permissions` asks it on another thread. `EventKitCalendar` is an actor with a serial queue of its own. It turns events and reminders into plain values, and no EventKit object leaves it. `CalendarService` keeps those values for the current month and for the last four months that an island showed. When EventKit reports a change, it reads the months on screen and the current month again. It reads any other month again when an island next shows it. Each month appears as soon as it is read. A single task does all the reading, and a change never stops it. An earlier version started over at each change, so during a long sync a month stayed blank until the changes ended. `CalendarBackend` is the protocol between the two. It exists because a verification copy must never ask for access to the user's calendars, so Debug builds can put `SampleCalendar` in its place.

The closed island shows the event whose countdown or start came last (`FeaturedEvent`). It needs no clock for that. `FeaturedEvent.nextChange` names the next moment at which the choice can change, and the service sleeps until then. The event counts as a live activity that began at that moment, so it takes the place of music that was already playing, and music that you start later takes it back. Opening the island on an event turns to the Calendar page. The next opening without an event returns to the page from before, unless you chose another one.

A ticked reminder stays where it was, checked, so a wrong click can be undone. That is its due day, or today for one that was overdue. EventKit finds completed reminders only by the day they were completed, so Mentra asks for all of them since a month ago, or since the first day of the month on screen if that is earlier.

## A typed event is read word by word

`EventDraft` splits the sentence into words (`TypedSentence`) and compares them with a fixed vocabulary of English, Portuguese and Spanish (`TypedVocabulary`). It takes the days first (`TypedDays`), then the time from what is left (`TypedClock`), so in `Friday 2-4pm` the 2 never becomes part of the date. The words that nothing takes are the title.

A sentence can hold several words that look like a day. `TypedDates` reads each one, and `TypedDays` gives it a score. A time beside it raises the score. A word before it that makes it part of a name, such as `Rua` or `with`, lowers it. So `Feira na Rua 7 de Setembro sábado 8h` is on Saturday, and the street stays in the title.

Two earlier versions asked `NSDataDetector` for the day and repaired its answer. It takes `Friday 2` for October 2 and finds no day in `segunda`, so common sentences kept going to the wrong day. Its answers also belong to macOS and can change with it.

A meal or a part of the day settles an hour that names neither AM nor PM: `Jantar às 8` is at 8 PM, and `Flight tomorrow morning at 6` at 6 AM. Without one, `às 3` and `at 3` are in the afternoon, and `3h` follows the 24-hour clock. An hour that has already passed today moves to the evening, so `Ligar às 8` typed at 5 PM is at 8 PM. Some words are a day only at times. `Reunião segunda com Ana` is on Monday, and `Segunda via do RG` is a title. In `5/1`, the region of the Mac says which number is the day. If that region puts the month first, a sentence that is not in English still puts the day first. The form shows what Mentra understood before it adds the event. `Tools/test-typed-events.sh` holds the sentences that must keep working, and reads them as if on each of the next 31 days. Some mistakes show only on some dates: `Meeting Saturday 2 to 3pm` was read as Saturday the 2nd, but only in a week whose Saturday was the 2nd.

## A copy is read once it holds still

macOS sends no notice when you copy something, so `ClipboardBoard` asks the system pasteboard for its change count twice a second. That costs 0.05% of a core. Everything else happens only after the count has changed.

The app that owns a copy can take seconds to hand over its data. So all reading and writing runs in an actor with a serial queue of its own, as for the calendar. That actor has to be the only one to touch the clipboard, because AppKit keeps one object for each pasteboard in a process, and two threads that use it at once crash the app. Only AppKit itself uses it elsewhere, on the main thread, while someone copies or pastes in a window of Mentra. That is why `tick()` does not look while Mentra is the active app. Once the next app comes to the front, the board reads what is on the clipboard then.

The form for a new event is the one exception. It takes the keyboard while another app stays the active one, so the board goes on looking while someone types there. Asking for the change count is safe: 1.3 million questions beside constant use of the same object never crashed, and only reading types or data did. So only a copy or a paste in that form could collide, and only within the milliseconds in which the board reads a copy.

An app raises the count when it clears the pasteboard. Then it writes its types one after another, and the count stays as it is. A look in between finds half of a copy, or a password without the mark that says so. AppKit can also show the old types for a few milliseconds after a clear. So the board reads a copy only after its types have stayed the same for 0.1 s, and drops what it read if they changed meanwhile. It goes on comparing them for two seconds, and takes the copy back when a mark arrives late.

`ClipPolicy` lists what Mentra must never record: the marks described on nspasteboard.org, the mark of a copy that comes from an iPhone, and the password apps. A copy belongs to the app that was in front when the board noticed it. When another app comes to the front, the board looks first and notes the new app afterwards. Otherwise a password copied right before the switch would count as a copy of the next app.

Some secrets carry no mark. Apple's Passwords gives its copies 60 s to live instead, and Safari and Chrome give the copies of a private window a few minutes. macOS knows that such copies belong in no history, and `NSPasteboard` says so in a private call, `_shouldExcludeFromHistory`. The board treats a yes as a mark. If a later macOS drops the call, the list still holds. A password manager inside a browser is a web page, which cannot set a mark. Chrome names the page that a copy came from, so the board skips the pages of extensions. In a browser that names no page, Mentra cannot tell such a password from any other text.

An empty pasteboard means that an app is about to write, or that it wiped what was there. Screen sharing and virtual machines can need seconds to write what was copied on the other computer. So only a pasteboard that stays empty for five seconds counts as wiped. Some password managers write an empty text instead, and that counts at once. The board then takes back the copy right before the wipe and no other. It takes nothing back when that was a copy it had skipped or never seen, or one that Mentra had put there itself.

A copied item can offer text and a picture at once. Plain text with RTF or HTML beside it wins, because spreadsheets and word processors add a picture of what they copy. A picture with only an address, only HTML or only blank text beside it stays a picture, because browsers and editors add those to an image.

macOS can ask the user before an app reads the clipboard. The board reads while `accessBehavior` is `.alwaysAllow` or `.default`. With `.default`, macOS asks at most once, and lists Mentra in System Settings only after that. In every other case the board reads nothing, and **Settings > Clipboard** says so.

## A copied file is never opened

A copy of a file is its address. `FileManager.displayName(atPath:)`, `NSWorkspace.icon(forFile:)` and some resource values of a `URL` open the file to answer. In Documents, Desktop, Downloads, iCloud Drive or on a removable disk, macOS then asks whether Mentra may access the folder, although the person only copied something. A file on a server that does not answer would also block the main thread while its icon loads. So the title of a file is the last part of its address, and its icon is the one of its type. That costs one thing: an app shows the generic app icon. `Tools/test-clipboard.sh` records a file under a sandbox rule that kills the test at the first read.

## The clipboard history is sealed file by file

`ClipVault` keeps one file for each copy and a file `index` with the order, the titles and the pins. AES-GCM seals each file together with its name, so no file can pass for another. The key is an item in the login keychain. Mentra makes it when it saves the first copy, never before.

The contents are written before the index that names them, and a file goes only after an index without it is on the disk. So a crash can leave a file that nothing names, and the next save deletes it. A crash cannot leave an index that names a missing file. Contents that could not be written, such as on a full disk, stay in memory. The saved index leaves them out, and every save tries them again.

The folder and the key both belong to the bundle ID. A copy of Mentra with another bundle ID has a folder of its own. Otherwise it would find files without a key and write over them.

A missing key is not the same as a failing keychain. Without the key nobody can open the files again, so Mentra starts over with the next copy. When the keychain fails for another reason, or the index does not open, the files may still be good. Mentra then leaves them alone and keeps new copies in memory until it quits. Settings says so, and **Delete All Copies…** starts over.

`ClipboardService` changes the list on the main actor at once, also while the board waits for a slow app, and hands the vault its writes one after another. Reading the contents of a copy waits for the writes before it, so a copy can be pasted as soon as it shows.

The same words copied again are one copy, with the newer formatting. A pinned copy is the exception and stays as it was pinned. The limit applies only while the history is on, so **Reset All Settings…**, which turns it off, deletes no copy.

## A click pastes because the island never takes the focus

The island's panel takes the keyboard only for a form of its own, so the app in front keeps its cursor while you click a copy. Mentra puts the contents on the pasteboard and then presses Command-V. An app gets the number of a key, not its letter, and V is key 9 on most layouts but key 47 on Dvorak. So `PasteKey` asks the current layout which key types V while Command is down. The list stays as it was until the island has closed, because the copy you clicked moves to the front.

The board may be waiting for a slow app when you click. A paste that comes seconds later could land in another app. So a click has one second. After that nothing changes, no key is pressed, and the row says `Clipboard Busy`.

The page forgets a click 0.4 s after the island closes. When the pointer comes back sooner, SwiftUI shows the same page again with its old state, and a page that still waits for an answer ignores every click.

## A dragged text carries only its words

SwiftUI adds the promise of a file to every drag that offers more than plain text and an address. A web view then waits for that file instead of inserting the words, and Mail composes its messages in a web view. So a drag of text offers the plain text, and a drag of a link offers the address. A click on the copy pastes the text with its formatting. A picture keeps the promise, because Finder takes a picture only as a file. A copy of several files has no drag, because SwiftUI carries one item at a time.

## A session's name comes from Claude Code's list of open sessions

The Claude app gives each new session a worktree with a random name, such as `epic-mclaren-070985`, and names the session after the first message. Up to 1.8.1 a row of the Agents page showed the last folder of the path, so it showed the random name.

Claude Code keeps a JSON file for each open session in `~/.claude/sessions`, with the session's ID and name. `ClaudeSettings.sessionNames()` reads them after each hook event and every 10 seconds. So a row shows the name during the first turn, and follows a rename. Ten files take 0.3 ms.

Claude Code does not document these files. If they change, a row shows the folder of the project, which is the part of the path before `/.claude/worktrees/`. A session without a name shows that folder too. Claude Code lists such a session under a name that it made up from the folder, with the source `derived`, and Mentra skips it.

Claude Code documents a `session_title` in the `SessionStart` and `UserPromptSubmit` events. But it comes only with a message, so the whole first turn would show the folder. The transcripts hold the name too, and Mentra never reads them.

## Features own their folders

Each feature in `Mentra/Features` owns its service, its views, its payload types and its preferences:

| Folder | Owns |
| --- | --- |
| `NowPlaying` | Music metadata, playback controls, the queue and the Up Next card, lyrics, output device menu, the player's keyboard shortcuts, Last.fm |
| `HUD` | Volume and brightness keys and their overlays |
| `System` | Battery, AirPods and Focus overlays |
| `Weather` | The weather page |
| `Calendar` | The day and month page, typed events, reminders, and the event in the closed island |
| `Agent` | Coding agent activity from Claude Code hooks |
| `Shelf` | Files dropped on the island, the Shelf page, the drop zones and AirDrop |
| `Clipboard` | What you copied, its encrypted files, the Clipboard page and the key press that pastes |
| `Equalizer` | Per-app EQ curves, applied through a Core Audio process tap |
| `LockScreen` | The Now Playing card above the lock screen |
| `FaceUnlock` | Face enrollment, the scan with liveness, and typing the password |
| `Update` | Finding, checking and installing a new version of Mentra |

The core never reads a feature's internals. It only uses the names the island renders: a service with `start()`, and views that take the service and the `NotchMetrics`.

## Preferences are declared once

Every preference is a `PrefKey` with a name and a default, declared as a `static let` on `Prefs` in the folder that uses it. SwiftUI views bind with `@AppStorage(Prefs.someKey)`, and other code reads `Prefs.get(Prefs.someKey)`. The key name and the default live in one place.

`AppDelegate` rebuilds the island windows only when a preference that shapes them changes. `UserDefaults.didChangeNotification` fires for every key, including writes SwiftUI makes for its own reasons. An early build rebuilt on every notification. The menu bar icon's `isInserted` binding writes on every scene update, so the app looped at 55% CPU. The fix compares a `WindowConfig` snapshot first, and the menu bar binding writes only real changes.

## Settings draws its own groups

`SettingsPalette` holds the colors of the Settings window, each with a value for light and one for dark. They come from the brand: burgundy, berry and rosy, on warm white or on black. The accent color in the asset catalog is burgundy in light and berry in dark, because burgundy on black has a contrast of only 2 to 1. The chosen pane stays burgundy in both, since its white text carries it. Green, amber and red mark states only, always beside a symbol and a word.

A pane is an ordinary `Form` with `.formStyle(.settings)` in place of `.grouped`. macOS offers no way to color the groups of a grouped form: `listRowBackground` and `backgroundStyle` do nothing there. So `SettingsFormStyle` puts a single row into the system's grouped form, covers the system's group with the color of the window, and draws the titles, groups and notes in that row. The controls still sit in a grouped form, so a toggle stays a switch at the trailing edge and a picker keeps its menu. Inside a grouped form, a section without a title hands over a title that is only empty space, so `TitleGroupNoteStack` leaves out every part that fits into no height.

Three details have a reason that the code does not show:

- Panes color a quiet text with `SettingsPalette.note`, not with `.secondary`. On a `Text`, `.secondary` is the text color at half strength, whatever second level the window sets, and that falls to a contrast of 3.5 to 1.
- macOS draws the highlight of the sidebar above or below `listRowBackground`, depending on the order of the clicks, so the chosen pane changed color in dark. `SystemHighlightRemover` turns off that drawing only, row by row. Turning it off on the whole list makes AppKit reload the list while SwiftUI builds it, and SwiftUI then skips a layout pass. The list still has its selection, and the arrow keys still move it.
- About scrolls although it fits. Without a scroll view, macOS gives the title bar a background of its own, a strip above the pane.

`SettingsGlow` is the brand's light: `mare` in light and `brasa` in dark. It rises from the bottom edge of the sidebar, below the last pane, so it is never behind text. On About it spans the whole window. The sidebar and the pane each draw their part of the same light, because the split view clips both.

The question that Mentra asks before it resets the settings or forgets a face is the system's own dialog, and keeps the system's colors.

## Now Playing needs a helper process

Since macOS 15.4, MediaRemote returns now-playing data only to Apple-signed clients. A test on macOS 27.3 confirmed it: Mentra's own process gets an empty dictionary, while the same code loaded into `/usr/bin/perl` reads the title, artist, timing and source app. So the `MentraBridge` framework is built as a separate target, embedded in the app, and loaded by `/usr/bin/perl` through `DynaLoader`. It streams JSON lines that Mentra parses into typed values at that boundary. `Tools/NowPlayingProbe` publishes a silent fake track, so you can test this path without playing audio.

## The queue comes from the playing app through MediaRemote

Music publishes its Up Next as MediaRemote's playback queue. The bridge reads it with `MRMediaRemoteRequestNowPlayingPlaybackQueue`: the current song and up to 12 after it, each with its info and artwork of about 96 px. The current song's item also carries its audio format and its AutoMix transition, which the quality badge and the AutoMix animation read. These are properties of private classes, so the bridge reads them by name inside `@try`. It looks up every queue function and key as an optional symbol, so a macOS without them still gets every other field.

The queue comes from the app itself, and an app without a queue might never answer the request. Each line waits for all of its reads, so the bridge first asks which commands the app accepts (`MRMediaRemoteGetSupportedCommands`). It requests the queue only from an app that accepts PlayItemInPlaybackQueue (131), RemoveFromPlaybackQueue (129) or ReorderPlaybackQueue (130). Even then, it gives up on the queue after 2 s, so a hung app cannot hold up the line. The lines of any other app carry no queue, audio format or transition.

Sending a queue command needs no helper. `MRMediaRemoteSendCommand` works from Mentra's own process, and its options dictionary names the song: `kMRMediaRemoteOptionContentItemID`, plus `kMRMediaRemoteOptionInsertAfterContentItemID` for a move. MediaPlayer decodes those options into the `MPRemoteCommandEvent` that the playing app receives, and `Tools/NowPlayingProbe` prints what it decoded. A move to the top of Up Next goes after the playing song's item.

Once a command is sent, `NowPlayingService.perform` applies it to the queue it holds (`UpNext.applying`), so the island shows the new order before the app reports back. The app's next line replaces that copy with the app's own queue.

## Shuffle and repeat come from the playing app too

An app publishes its shuffle and repeat modes as options of the commands it accepts, SetShuffleMode (26) and SetRepeatMode (25). Music does so while it has a queue. MediaRemote numbers the shuffle modes 1 for off, 2 for albums and 3 for songs, and the repeat modes 1 for off, 2 for one and 3 for all. The bridge writes them on each line as `shuffle`, true or false, and `repeatMode`, and leaves out a mode that the app does not offer. It also asks MediaRemote to announce changes of the commands (`MRMediaRemoteSetWantsSupportedCommandsChangedNotifications`). Before it did, a change in the app reached no line. The buttons therefore follow the app, even when you change a mode in Music while the island is open.

A press sends the same two commands from Mentra's own process, which needs no Automation access. The app changes its queue at once and publishes the new mode about 100 ms later, so a line with the new queue and the old mode arrives in between. In a test, a button that lit at the press and then believed that line went out and lit again. `NowPlayingService.perform` therefore holds the modes that show, with the press applied to them, for three seconds (`requestedModes`). The bridge gives up on a slow queue after two seconds, so the hold outlasts even that. Then the buttons show only what the app says, and a command that the app refused turns its button back. A new song ends the hold early, because a favorite belongs to one song.

AppleScript serves the rest: favorites in Music, shuffle and repeat in Spotify, and the app chosen under **Source** while another app holds Now Playing. In that last case nothing publishes the app's modes, so the buttons keep the ones that showed last. AppleScript also turns shuffle on in Music when Mentra has Automation access. MediaRemote's command has to name songs or albums, while AppleScript leaves the kind of shuffle to the setting in Music. MediaRemote's LikeTrack is no substitute for a favorite, because in Music it means **Play More Like This**. Nobody has measured what Spotify publishes, so Mentra does not trust it yet.

## Every permission is declared once

A macOS permission is one `Permission` in `Mentra/Core/Permissions/KnownPermissions.swift`: its name and page in System Settings, the steps on that page, how to read its status, and how to ask. The initializer needs each of them, so a new permission cannot leave one out. `PermissionRow` shows any permission under Settings, and `PermissionButton` asks for it anywhere else. Up to 1.8.0, eight permissions had six kinds of rows and five types for their status. Two of their buttons did nothing.

No feature keeps the status of a permission. `Permission.isAllowed` gives the current one, and `Permissions.didRefresh` tells every service to look again. `Permissions` posts it when Mentra becomes active, when macOS reports a change, and after each click. In 1.8.0 `WeatherService` kept a copy. macOS sent the location permission 27 ms after `CLLocationManager` was made, and the service began to listen later. So Mentra never learned that it had the permission.

A click on **Allow…** never ends in nothing. If Mentra already has the permission, the row changes to **Allowed**. If macOS has not asked yet, macOS asks. After a refusal, or after a first click that brought no answer, the button opens the page in System Settings. A second click within a second does nothing, so a double-click does not open the page beside the dialog. So when a new macOS stops showing one of its dialogs, the user needs one more click and no update.

Some questions are slow. EventKit took 40 ms to say that Mentra may not read the calendars, and 149 ms once. Such a permission is `.slow`. `Permissions` asks on another thread, keeps the last answer, and drops an answer that arrives after a newer one. A screen that reads an answer older than a second starts a new look, and changes when the new answer arrives. Becoming active is not enough, because opening the island never makes Mentra active. The location has no answer until macOS sends the first one, and asking before that costs 5 ms each time. Until then it counts as not asked. The clipboard belongs to the thread of `ClipboardBoard`, so `ClipboardService` asks the board and passes the answer to `ClipboardAccess`.

A Debug build with another bundle ID is a test copy (`Permissions.isTestCopy`). In a dialog of macOS it has the same name as the user's Mentra. So in a test copy **Allow…** only pretends that the user agreed, and `DeviceLocator` never reads the location.

## Only System Settings gives control of the Mac

The volume keys, pasting and Face Unlock need the right to control the whole Mac, which is `Permission.macControl`. `AXIsProcessTrustedWithOptions` with the prompt option used to open a dialog for it. Since macOS 27.3, the dialog opens only for apps with Apple's entitlement for assistive technology, such as screen readers. For every other app the call returns `false`, as it does while a user has not answered yet. So nothing told Mentra that no dialog came. The only trace is in the system log, where the subsystem `com.apple.accessibility.per-app-access` says `phase=notEntitled`. On 27.3 a missing permission therefore counts as denied, and the button opens **System & App Protection Override**. The address `Privacy_Accessibility` leads to that page, and to **Accessibility** on older versions.

Mentra still makes the call first, because it lists Mentra in the menu of the page's **+** button, under **Recently Requested**. An app stays there for 8 minutes. A check without the prompt lists it too, but only once after each launch, and Mentra runs all day.

On that page the user lets an app control the whole Mac or only chosen apps. With chosen apps, `AXIsProcessTrusted` already returns `true`, and macOS creates the event tap for the volume keys. But in the code of macOS 27.3 (26C62) such a tap never gets a media key, and the window server refuses the keys that Mentra posts. So Mentra asks for `kAXTrustedCheckTargetAllApplications`, which is `true` only for the whole Mac.

## Credentials live in the login keychain

The Last.fm session and shared secret, the Apple Music developer token, and the key of the clipboard history are login keychain items. `KeychainItem` names each item's service after Mentra's bundle ID plus a suffix, such as `app.mentra.Mentra.lastfm`, so the verification copy, which runs as `app.mentra.Mentra.verify`, never reads the user's items.

## Mentra replaces itself only with the same app

`UpdateService` asks the GitHub API for the latest release when Mentra starts, every six hours after that, and each time the Settings window opens. One `UpdateState` holds everything the About pane shows, from `checking` to `failed`. A check never interrupts a download or an install, and a failed check never hides a release that an earlier one found. The check for the Settings window is in `SettingsWindowController.show`, not in the pane. The closed window stays alive, and SwiftUI does not call `onAppear` when it opens again.

Coming from GitHub does not make a download trustworthy. Mentra trusts the code signature, and `UpdateTrust` checks it in this order:

1. The disk image must be signed by the team of the running app. Mentra checks the image before it mounts it.
2. The app inside must meet the designated requirement of the running app, which names its bundle ID and its team. macOS uses the same rule to decide that two builds are one app, so an update that passes also keeps the user's permissions and keychain items.
3. The version of the app inside must be the version of the release. An old build published under a new number does not pass.

The copy that passed waits until the user restarts Mentra, which can take days, so Mentra checks it again right before it installs it. The copy waits on the same volume as the installed app, and installing is `FileManager.replaceItemAt`. An app cannot open itself after it quits, so a shell process waits for Mentra to exit and opens the new version. It starts before the swap, and Mentra stops it when the swap fails. A failed update therefore leaves the old version running and nothing waiting.

A build signed for development has a different designated requirement. It finds new versions but refuses to install them.

Mentra mounts the image with `hdiutil`. macOS 27 deprecates that command in favor of `diskutil image attach`, but Apple does not say which versions of macOS accept its `--nobrowse` option. `hdiutil` takes the same options on every version that Mentra supports.

The download is written in chunks from `URLSession.bytes(for:)` to a folder of its own. `URLSession.download(for:)` leaves its partial file in the temporary folder when it is cancelled.

## Child processes are read line by line, never with `FileHandle.bytes`

Mentra reads two long-running child processes: the Now Playing bridge in perl, and `log stream`, which reports Focus changes. `FileHandle.bytes` serves every handle in the app from one reader. While one quiet pipe waits for data through it, every other read through it waits too. During development, the Focus history read waited 26 seconds behind the quiet `log stream` read, until that stream exited. Both readers now use `FileHandle.lines()` (`Mentra/Core/PipeLines.swift`), which reads each handle with its own readability handler.

## Lock-screen windows live in a private Space

macOS has no public API to draw over the lock screen. `LockScreenSpace` (`Mentra/Core/LockScreenSpace.swift`) moves lock-screen windows into `PrivateSpace.lockScreen`, a window-server Space at absolute level 400, above the lock screen's own Space. Every window attached there is a borderless, non-activating panel that never becomes key, so the password field keeps keyboard focus.

Two of the private functions involved, `SLSShowSpaces` and `SLSSpaceAddWindowsAndRemoveFromSpaces`, return nothing. An early version read a result from them and got a leftover register value. `attach` now asks the window server which Spaces hold the window, and reports success only when Mentra's Space is among them.

`LockStateMonitor` (`Mentra/Core/LockStateMonitor.swift`) is the one source of truth for the lock state. It reads `CGSessionCopyCurrentDictionary()` and uses the lock notifications only as a cue to look again.

## Full screen is detected by Space type

On a notched display, a maximized window has the same frame as a full-screen window, so window bounds cannot tell them apart. An early version hid the island whenever a maximized Safari window was in front. Mentra now asks the window server for the type of each display's current Space (`SLSCopyManagedDisplaySpaces`). Type 4 is a full-screen Space.

## Debug builds can be driven by scripts

Debug builds listen for the distributed notification `app.mentra.debug` (`Mentra/App/DebugCommands.swift`). `Tools/mentra-debug.sh` sends commands that post sample overlays, expand or collapse the island, act out a file drag or drop, dump its state, or render it to a PNG with `ImageRenderer`. Rendering needs no screen-recording permission, so the island can be checked from a terminal.

The music player has its own commands. `state` also reports the song that shows, its queue, its audio quality and transition, and the island's key focus. `queue play|remove N` and `queue move N M` call `NowPlayingService.perform`, as a click does, so the command takes the real MediaRemote path. They act only on the queue that `Tools/NowPlayingProbe` publishes, whose items are named `probe-…`. When the probe stops, the island shows the user's own player again, and a script must never change the user's Up Next. `queueview`, `key` and `upnext` show the queue, run a shortcut's action and post the Up Next card. `shuffle press` and `repeat press` run what the two buttons run, and `shuffle on|off` and `repeat off|all|one` what their right-click menu runs. All four act only while the probe plays. A copy that hides behind the desktop picture never runs AppleScript, so it cannot make macOS ask for Automation access. `transition` and `quality` make the shown song report an audible transition or an audio quality. They edit each report of the song until it changes, so a bridge line that arrives between two snapshots does not undo them.

A Debug build with a bundle ID of its own, as the verification copy has, never sees the user's clipboard or keychain. It watches a pasteboard of its own, keeps its key in memory and never presses a key. There, `clipboard copy` writes to that pasteboard as another app would, and `clipboard front` names the app in front. Everything after that is the real path. The writing runs on the board's own queue, because one pasteboard object must not serve two threads.
