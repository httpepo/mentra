# Calendar

The Calendar page shows the items of one day on the left and the month on the right. The events come from the calendars of the Calendar app, and reminders join them once the user turns them on. The right side also shows the details of an event, or the form for a new one. While an event is near, the closed island shows it: a countdown from 10 minutes before the event starts, then a ring with the time that is left.

## Sub-features

- `calendar-page` adds the Calendar page while the page is on (the default), and opens on today.
- `calendar-access` asks macOS for access only when the user clicks **Allow…**, and points to System Settings after a refusal.
- `calendar-day` lists the day's items: events that last all day, reminders without a time, then the rest by time. A past event is dimmed, and the running one says how much of it is left. A day with more items than fit scrolls.
- `calendar-month` marks today, the chosen day, and the days that have items. A click chooses a day, the arrows change the month, and a click on the month's name returns to today.
- `calendar-details` shows an event's calendar, time, place and notes, and opens it in Calendar.
- `calendar-join` opens the event's Google Meet, Zoom, Teams, Webex or FaceTime link.
- `calendar-notch` shows the event in the closed island, against music and agents by the rule for live activities.
- `calendar-new` adds an event from typed text, and shows the title, date and time it understood before that.
- `calendar-reminders` lists reminders and completes them. Overdue ones show on today.
- `calendar-settings` turns the page, the closed island's event, reminders and each calendar on and off.

## How to get to it (user POV)

- Hover over the notch and swipe to the Calendar page, or click its page dot.
- Hover over the notch while it shows an event.
- On the page, click a day, an event, a reminder's circle, **Join**, the arrows, the month's name or the plus button.
- Use **Settings > Calendar**.

## Driving it with mentra-verify

Preconditions:

- A run launched with `mentra-verify launch --seed weather.pageEnabled -bool false --seed calendar.showsReminders -bool true`. `mentra-verify doctor` exits 0.
- The copy has no access to the user's calendars, and a run must not ask for it. Every step uses a sample calendar: `mentra-verify cmd "calendar sample SCENE"`, with the scene `running`, `soon`, `crowded`, `empty`, `asking`, `denied` or `failing`. `soon` takes the minutes until the event, such as `calendar sample soon 1`, and starts 8 minutes ahead without them.

- **First use (debug stand-in).** Run `mentra-verify cmd "calendar sample asking"`, `mentra-verify cmd expand`, `mentra-verify cmd "page calendar"` and `mentra-verify shot calendar-asking`. The state reads `calendar=notAsked`. The left side shows **See Your Day Here** with **Allow…**, the right side shows the month without dots or a plus button. The scene `denied` shows **Calendar Access Is Off** with the steps and the same button.
- **Day and month (debug stand-in).** Run `mentra-verify cmd "calendar sample running"`, `mentra-verify expect items=5 5` and `mentra-verify shot calendar-running`. The picture shows `Today`, five items, `27 min left` or less and **Join** on `Design sync`, and dots in the month. Run `mentra-verify cmd "calendar turn 1"` and `mentra-verify shot calendar-next-month`. The month changes, and the day on the left stays.
- **Details (debug stand-in).** Run `mentra-verify cmd "calendar turn -1"`, `mentra-verify cmd "calendar open 3"`, `mentra-verify expect side=event 5` and `mentra-verify shot calendar-details`. The right side shows `Work`, `Design sync`, its time, its notes, **Join** and **Open in Calendar**.
- **Closed island (real path for the choice and its timer, sample data).** Run `mentra-verify cmd collapse` and `mentra-verify expect activity.calendar 45`. `mentra-verify shot calendar-notch-running` shows a ring and the minutes left. Run `mentra-verify cmd "calendar sample soon 1"`, and `mentra-verify shot calendar-notch-soon` shows a calendar symbol and `in 1m`. At the next full minute the state changes from `featured=soon:"Design sync"` to `featured=running:"Design sync"`, with no other command.
- **Motion (debug stand-in for the pointer, real pixels).** With `presentation=activity.calendar`, run `mentra-verify film calendar-motion-open expand`, `mentra-verify film calendar-motion-details "calendar open 3"`, `mentra-verify film calendar-motion-month "calendar close"`, `mentra-verify film calendar-motion-page "page nowPlaying"`, `mentra-verify cmd "page calendar"` and `mentra-verify film calendar-motion-close collapse`. Each prints `CLEAN`.
- **Cost.** With the page open, run `mentra-verify cpu 6 calendar-page` twice. The lower of the two reads about `cpu=0.03% instructions=0M/s`. The page draws itself again once a minute, so a run across a full minute reads up to `0.7%` and `11M/s`.
- **Page after an event (debug stand-in).** With `featured=running`, run `mentra-verify cmd "page nowPlaying"` on the closed island, then `mentra-verify cmd expand`. The state reads `presentation=expanded.calendar`. Run `mentra-verify cmd collapse`, `mentra-verify cmd "calendar sample empty"` and `mentra-verify cmd expand`. The state reads `presentation=expanded.nowPlaying`, the page from before the event.
- **Typed event (debug stand-in for the reading).** Send each text with `mentra-verify cmd "calendar draft TEXT"`, then read `draft=` in `mentra-verify state`. `Almoço com Ana amanhã às 13h` gives the title `Almoço com Ana` and tomorrow from 13:00 to 14:00. `Reunião segunda das 14h às 15h30` gives Monday from 14:00 to 15:30. `Treino 10h30` gives 10:30 in the morning at any time of the day. `Jantar amanhã às 8` gives 20:00. `Pagar boleto dia 5` and `Trip January 3` give `allDay`. `Gym in 2 hours` starts two hours from now. `Tools/test-typed-events.sh` checks 260 sentences without the app, as if on each of the next 31 days.
- **Completing a reminder (real path in the service, sample data).** Run `mentra-verify cmd "calendar check 4"` and `mentra-verify shot calendar-checked`. `Send the press kit` is checked, dimmed and struck through.

## Gotchas

- `calendar new` opens the form, and then the island takes the keyboard from the app in front until the form closes. Send it only while the user is not typing, and close the form with `calendar close` right after. `calendar type TEXT`, `calendar press return` and `calendar press escape` put key events in Mentra's own queue, so they prove the field, the Return key and Esc without Accessibility access. They do nothing unless the state reads `fieldFocus=true`. A key event that no view handles reaches the shortcuts of Mentra's Edit menu, and a test that typed a `d` without focus made macOS open its Dictation dialog on the user's screen.
- The items of `running` are placed around the current time. Late in the evening some of them fall on the next day, and in the first two hours of a day `Stand-up` falls on the day before. `items` is lower then, and the items after the missing one have lower numbers for `open` and `check`.
- `snapshot` draws the text field and the calendar menu of the form as yellow boxes, and a scrolling day as an empty list. That is `ImageRenderer`, not the app. `shot` shows the real ones.
- Not provable with this skill, because the copy has no access: reading, adding and completing through EventKit, **Open in Calendar**, and the system's own prompt.
