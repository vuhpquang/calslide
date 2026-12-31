# CalSlide — notes for Claude

CalSlide is a **read-only** calendar viewer: a timeline of day columns where the day under the pointer
slides open (modelled on Timeslide's interaction, with its own look). macOS (`macos/`, Swift
Package, macOS 26+) and Android (`android/`, Kotlin + Compose, Android 14+; section "Android" below). Repo `vuhpquang/calslide` (public), branch
`main` (also the release branch — push straight to it). Bundle id `com.vuhpquang.calslide`.

- Spec: `docs/superpowers/specs/2026-11-29-calslide-design.md`. Plan: `docs/superpowers/plans/2026-11-29-calslide-macos.md`.
- What's next (what to try by hand, the owner's next-phase requests, Android): `docs/roadmap.md`. Read it before
  picking up new work.
- Calendars come from EventKit only (everything macOS syncs: iCloud, Google, Exchange, CalDAV, ICS).
  **Never write to the event store** — `ReadOnlyTests` allows `import EventKit` / `EKEventStore` only in
  `Data/EventKitSource.swift` and bans EventKit's write calls (`save(`, `remove(`, `commit(`, …) in that file.
- No network except app-shell's updater and TelemetryKit (anonymous usage to Pulse, `App/Usage.swift`:
  `Usage.opened(.<feature>)` = `feature_opened {feature}`, each id at most once per 10 min; ids in `UsageFeature`
  are a file format, never rename; never calendar content in props; configured only for non-headless runs,
  DEBUG sends nothing unless `APPSHELL_TELEMETRY_SEND=1`). Snapshots, README and portfolio images use fixture data only.
- Design system: `DESIGN.md` (direction C "Horizon", tokens in `macos/Sources/CalSlide/DesignSystem/Theme.swift`). Read it before UI work.
- Author/About strings follow the hub's `.claude/rules/app-shell.md` (app-shell kits in `macos/Vendor/app-shell`).

## Commands (from `macos/`)

```bash
swift build && swift test
CALSLIDE_SNAPSHOT=/tmp/calslide-shots .build/debug/CalSlide          # offscreen renders on fixtures (DESIGN.md §11)
CALSLIDE_FIXTURES=1 swift run CalSlide                                 # debug run on fixture calendars
swift build -c release && CALSLIDE_BENCH=1 .build/release/CalSlide     # timeline + tiles frame bench (fixtures)
```

## Performance

The slide must hold 120 Hz: a timeline frame (frame build + draw) has an 8.3 ms p95 budget.
`CALSLIDE_BENCH=1` sweeps the open day across a 31-day month (120 steps × 3) at 1180 × 622 pt, 2×, then
the open tile across the month grid row by row, and prints p50/p95. Release build, 2026-11-29 (Apple
silicon, 0.2.0 with the off-hours wash and ZenTask support): **timeline stacked p50 2.1 ms / p95 2.5 ms;
time slots p50 3.2 ms / p95 3.8 ms; tiles stacked p50 3.0 ms / p95 3.4 ms; tiles time slots p50 2.7 ms /
p95 3.0 ms** (before 0.2.0:
2.3 / 3.1 / 3.4 / 2.6 ms p95); the frame build is ~0.02 ms (everything
per-day is cached per store revision). Tiles stacked costs most: ~35 tiles of text whose truncation
changes as the slide resizes them (truncated lines are cached per 2 pt width bucket).
0.3.0 with 50 highlights (tints, pills, band marks; the bench adds them): timeline stacked p95 3.0 ms, time
slots 4.4 ms, tiles stacked 3.9 ms, tiles time slots 3.4 ms, year zoom stacked 3.9 ms / time slots 4.8 ms.
0.4.1 against 0.4.0, 2026-12-29, runs alternated on a Mac under heavy load (so slower than the figures above):
p95 3.3–3.4 ms against 3.4–3.7 (timeline stacked), 4.4–4.6 against 4.7–5.2 (time slots), 3.8–4.1 against 4.0–4.5
(tiles stacked), 3.1–3.9 against 3.5–3.7 (tiles time slots): no slower.
What it cost before: translucent fills over full-height columns (the weekend wash) dominated at 6–7 ms
p95; the palette now pre-composites it into an opaque colour. Event fills are opaque too (composited over the
canvas), which took tiles stacked from 5.7 to 3.4 ms p95. Keep large fills opaque. The palette is
resolved once per appearance and each calendar's fill/tick colours once per store revision.

## Layout

- `macos/Sources/CalSlideCore` — pure: `DayIndexer` (day 0 = 2001-01-01 in the calendar's zone; keep ONE
  instance per app, it caches day starts), `TimeSpan` (zoom/pan, 7…366 days), `ColumnLayout` /
  `SlideWeighting` (the slide), `TileLayout` / `MonthGrid`, `EventLayout` (bucketing, lanes, overlaps,
  all-day rows), `HourRange` (≥ 4 h), `DetailLevel`.
- `macos/Sources/CalSlide` — the app:
  - `App/` — scenes, `AppEnvironment` (the one indexer/prefs/store/timeline), `Prefs` (every `calslide.*`
    key; persisted raw values are a file format), `ViewCommands`, app-shell glue, `Bench`.
  - `Data/` — `EventSource` (`EventKitSource` read-only, `FixtureSource`; `DataSourceChoice` picks fixtures
    under `CALSLIDE_FIXTURES=1` / `CALSLIDE_SNAPSHOT`), `CalendarStore` (month cache, hidden calendars,
    busy hours for the year band, selection).
  - `Timeline/` — `TimelineModel` (input → span/hover/open day/spring), `TimelineCanvas` (one NSView, display
    link only while moving), `TimelineRenderer` (+ the shared drawing pieces), `OverviewBand`,
    `HoverCard`, `EventDetailPopover`.
  - `Tiles/` — `TilesCanvas` (a `TimelineCanvas` subclass) and `TilesRenderer`, the month grid.
  - `UI/` — window, toolbar items, sidebar, access states, Settings panes, `Snapshot`.
  - `DesignSystem/` — `Theme` tokens, `AccentChoice`.

## Gotchas

- Hour gutter (0.4.1): with time slots on, `TimelineModel.gutter` (44 pt; 0 in Tiles and in stacked mode) is the
  hours' own column. `columns(width:)` already starts after it, `day(at:)` is nil inside it, and pan / zoom
  measure from it: never turn an x into a day with `x / width`. The renderer clips the days, their hit regions
  and pill regions to it.
- Open in Calendar: `CalSlideCore/CalendarAppLink` copies the link EventKit makes itself (undocumented; read from
  `-[EKEvent showEventURLString]` on macOS 27.3): `calendarItemIdentifier`, not the external one, and the
  occurrence's date only when the event has recurrence rules. If a macOS update breaks it, read that again.
- The sidebar's width is remembered by AppKit's split view autosave ("main, SidebarNavigationSplitView"), not by
  `Prefs`; renaming the window's id `main` would lose it.
- Appearance and working time (0.2.0): `calslide.appearance` (`system`/`light`/`dark`) is applied through
  `AppEnvironment.followAppearance()` (`NSApp.appearance`), not by `Prefs`. `calslide.workDays` (Calendar
  weekdays, may be empty), `calslide.workStart` / `workEnd` (minutes, 30-min steps, invalid → 540 / 1080),
  `calslide.shadeOffHours`; `calslide.shadeWeekends` keeps its key (UI: "Shade days off"). Forced-appearance snapshots (`appearance-{dark,light}-forced-*`) render with no appearance of their own, so a Mac already in Dark Mode is only proven by the Light ones. Days off come from
  the work days (`DayHeader.isDayOff`, cached per `workDays`), not the locale's weekend. Logic in
  `CalSlideCore/WorkingTime`.
- Time-slot lanes use the *drawn* height: `EventLayout.timedFrames(minSpan:)` assigns lanes on
  `max(end, start + minSpan)` where `TimelineData.minSpan` = (`Slots.minBlock` + gridLine) / hour-area height
  for full-detail columns (`minTick` otherwise), so a 30-minute item drawn 16 pt tall can't paint over the
  next one. Cached slot days carry `minSpanKey` and are rebuilt when it changes (resize, tick ↔ full). Tiles
  derive it from each tile's event-area height and slot level (`tilesFrame`), so most tiles (2 pt ticks) are
  unchanged. The year band and density bars ignore done tasks (`busyHours`, `allDayColor`).
- ZenTask tasks (0.2.0, **not advertised**: no README, portfolio, App Depot or release-notes mention).
  ZenTask's Mac app writes `~/Library/Application Support/ZenTask/calendar-feed.json` (Debug builds
  `ZenTask-dev/`; version 1, `JSONEncoder` `.sortedKeys`, `color` omitted when nil, replaced atomically about
  1 s after its data changes). CalSlide reads only that file (`CalSlideCore/ZenTaskFeed` decodes it; nil =
  no data for garbage, half-written or version ≠ 1). `Data/ZenTaskSource` watches the **folder**
  (`DispatchSource`, the file is replaced by a rename) and rechecks on `didBecomeActive`;
  `Data/CombinedSource` = EventKit (or fixtures) + the feed's lists as calendars `zentask:<listId>` in a
  "ZenTask" group, events with `zentask://task/<taskId>` urls and `isDone`. `calslide.zentask` (default on)
  off = nothing ZenTask anywhere; hiding lists uses `calslide.hiddenCalendars` like any calendar. Settings →
  Calendars shows its ZenTask section only while the file exists. DEBUG-only
  `CALSLIDE_ZENTASK_FEED=<path>` points at a hand-written feed (also in fixture runs, which otherwise never
  read the real file). `ReadOnlyTests` bans `URLSession`, `URLRequest`, `NWConnection`, `import Network`,
  `NSURLConnection` in `Sources/` (app-shell's updater lives in `Vendor/`).

- Calendars permission (TCC) and in-app updates both pin the designated requirement of
  **"CalSlide Self-Signed"** (sha1 `d6c26e67…05e5`, `macos/scripts/release-requirement.txt`). Backup:
  `~/.config/calslide-signing/` (never commit, never print the password). Recreate only with
  `macos/scripts/make-signing-identity.sh` on a new Mac by importing the backup, never a new cert.
- Not notarized: first launch from a downloaded DMG needs Privacy & Security → Open Anyway.
- Debug builds use the defaults suite `com.vuhpquang.calslide.debug`; snapshot runs a throwaway suite;
  tests use their own suites. Never point tests at `CalSlideDefaults.store`.
- `ReadOnlyTests` (case-insensitive): only `Data/EventKitSource.swift` may import EventKit or name
  `EKEventStore`; that file may not contain `save(`, `remove(`, `commit(`, `reset(`, `saveCalendar`,
  `removeCalendar` or `requestWriteOnlyAccess` anywhere (comments included); elsewhere, lines mentioning a
  store may not call `.save(` / `.remove(` / `.commit(` / `.reset(` — name things so innocent code doesn't trip it.
- Highlights (0.3.0): `calslide.highlights` = JSON array of `CalSlideCore/Highlight` (`id`, `label`, `color` preset
  raw value, `start`/`end` as `yyyy-MM-dd` calendar dates, inclusive; a file format: add fields, never rename;
  unknown colour → gray; ≤ 366 days; `Prefs.addHighlight/updateHighlight/removeHighlight` sanitize). Days are
  mapped to indices through `HighlightIndex` (built once per highlight list in `TimelineData` / `OverviewBand`,
  never per day per frame) and `Highlights.bars` packs the label pills (they sit above the events' all-day
  rows, so `AllDayItem.isHighlight`, no hit region). Tint fills are opaque, pre-composited per surface in
  `TimelinePalette.tint(_:over:)`. Right-click a day → Show Day Summary (calls `TimelineModel.showDaySummary`,
  the hook Task 3 fills) / Highlight… / Edit / Remove; dragging across day headers (Timeline) or tile date
  lines (Tiles) selects a range (`TimelineModel.selection`) and opens the editor popover
  (`Timeline/HighlightEditor.swift`, also used in Settings → Highlights).
- Day summary (0.3.0): `TimelineModel.summaryDay` drives a sheet on the main window (`MainView` →
  `UI/DaySummary/DaySummarySheet` → `DaySummaryView`, direction C "Day ribbon"; numbers from
  `CalSlideCore/DaySummary`, lists split by `allDayEvents` / `schedule` / `extraTasks` so no item shows twice;
  `CalendarStore.isLoaded(day)` tells "month still loading" from "nothing on this day"). ‹ › = `moveSummary`
  (the span follows, `reveal`). Opens by double-click on a day (not an event), a click on a header date / tile
  date line (a one-day header drag), Space / Return on the open or hovered day, the context menu, View → Show
  Day Summary (Space; enabled only while the main window is key, `ViewMenuState.canvasKey` — a no-modifier menu
  key would take Space from other windows' controls; checked that it never fires while a text field is being
  edited) and View → Highlight Day… (⌥⌘H).
- Time zone / locale changes (0.3.0): `DayIndexer` copies share one state; `AppEnvironment.useCalendar(_:)`
  (on `NSSystemTimeZoneDidChange` / `NSCurrentLocaleDidChange`) calls `indexer.update(calendar:)`, which bumps
  `generation`; `TimelineData`, `OverviewBand` and the month-grid cache rebuild when it changes, the store
  refetches (`calendarChanged()`), and the timeline recentres on the same calendar date. Anything new that
  caches day indices or day-derived strings must key on `indexer.generation`.
- ZenTask feed (0.3.0): the folder watcher reloads only when `calendar-feed.json`'s modification date or size
  changed (`ZenTaskSource.reloadIfChanged`); a feed or setting change swaps just the `zentask:` events in the
  loaded months (`CalendarStore.tasksChanged`, via `CombinedSource.onTasksChange`), no EventKit refetch; task
  URLs are `zentask://task/<percent-encoded id>` (`ZenTaskFeed.taskURL`). Done-task fills are translucent so
  they take the wash or tint under them (`EventPaint` with `emphasis < 1`).
- Calendar access granted (or withdrawn) in System Settings while the app runs: `EventKitSource` rechecks on
  `didBecomeActive`, recreates its `EKEventStore` on the grant and fires `onChange`; the store then queues
  every month a view asked for.
- `CalendarStore` loads months through one queue, most wanted first (visible days' months, then the
  padding, then the year band, nearest first; re-ranked per fetch) and bumps `revision` as each lands.

## Releasing

```bash
cd macos
DRY_RUN=1 INSTALL=1 scripts/release.sh X.Y.Z               # preview in /Applications, nothing committed
INSTALL=1 scripts/release.sh X.Y.Z /abs/path/notes.md      # bump, test, build, verify signer, tag vX.Y.Z, push, GitHub release (Latest, CalSlide.dmg), install
PUBLISH=0 INSTALL=1 scripts/release.sh X.Y.Z /abs/notes.md # office: commit + tag locally only
```

Once published, both release scripts (Mac, Android) delete their build folders; not with `PUBLISH=0`.

Then from the hub: the **first** catalog publish is `scripts/depot-publish.sh calslide --meta` (creates the
app in the App Depot catalog from `docs/app-depot-apps.json`), then `scripts/depot-publish.sh calslide` after
each release (must print `published`), and bump the pointer
`chore: bump calslide submodule (CalSlide X.Y.Z)`. Android releases are separate (below).

GitNexus can't parse Swift; don't run `npx gitnexus analyze` in this repo.
In the hub, bump the pointer with `git add projects/calslide` and commit `chore: bump calslide submodule`.

## Android (`android/`)

Its own version (`android/VERSION`), tags and design notes (`DESIGN.md` §13); spec
`docs/superpowers/specs/2026-12-29-calslide-android-design.md`. JDK 17:
`export JAVA_HOME=$HOME/Library/Java/JavaVirtualMachines/corretto-17.0.13/Contents/Home`.

```bash
cd android
./gradlew :app:testDebugUnitTest :app:assembleDebug     # debug app = com.vuhpquang.calslide.dev, sends no usage data
scripts/seed-emulator.sh emulator-5556                  # made-up calendars, emulators only (CLEAR=1 removes them)
./gradlew :app:assembleDebug :app:assembleDebugAndroidTest   # GestureTest (fingers), PointerTest (pen, mouse, keys, resize; needs a tablet AVD), FrameTest (frame times per view). Install both
adb -s emulator-5556 shell am instrument -w com.vuhpquang.calslide.dev.test/androidx.test.runner.AndroidJUnitRunner
scripts/release.sh X.Y.Z /abs/notes.md                  # HEAD must be origin/main; tag android-vX.Y.Z, never Latest
```

Then from the hub `scripts/depot-publish.sh calslide-android` (first time with `--meta` before it).

- **Read-only:** `READ_CALENDAR` only. `ReadOnlyTest` scans the sources and manifests, `release.sh` checks the
  built APK. Only `data/CalendarProvider.kt` may touch the provider.
- **GitHub's Latest stays a macOS release** (the Mac's updater reads it): `release.sh` passes `--latest=false` and
  checks afterwards. The Android updater lists the releases and takes `android-v*` with its APK.
- Signing: `~/.config/calslide-android-signing/` (keystore + `keystore.properties`, never commit, never print).
  Android only installs an update signed with the same key, so losing it means every phone has to reinstall.
  `scripts/release-signer.sha256` pins the certificate. `scripts/make-keystore.sh` refuses to replace a key.
- `core/` is a port of `CalSlideCore` with its tests: a fix in the slide, lanes, spans, tiles, summary or highlights
  belongs in both. Left out on purpose: the Mac's Click mode and ZenTask's tasks (`DaySummary` has events only).
- `core/Highlights.encode` / `decode` is the Mac's `calslide.highlights` JSON, readable both ways: add fields, never rename.
- Colours come from `Palette.of(dark, accent, system)`; there is no fixed light or dark palette. `accent` is for fills on the
  canvas, `accentText` for anything read. `accent` in the preferences holds the Mac's raw form (`teal` …, `system`, `custom:#RRGGBB`).
- Times are epoch milliseconds; a day is a count of dates from 2001-01-01, so it doesn't depend on the zone. All-day events
  are stored in UTC: always go through `AllDay.localRange`.
- `timeline/DayModel` is what the two views share (open day, summary, selection, a pointer's hold); `TimelineModel` and
  `GridModel` move their own geometry, `app.days` is the one on screen and `app.show(view)` hands the open day over.
  `DayPainter` is the drawing they share with the widget (`WidgetPainter`): change an event's or a highlight's look there.
- Today's look is `Prefs.todayStyle` (`core/TodayStyle`; keys `today.border`, `today.background`, `today.badge`). Three painters
  draw today: `TimelineRenderer`, `MonthRenderer` and `WidgetPainter`; `TodayStyleTest` draws each with every
  combination and looks at the pixels.
- The view is stored as `timeSlots` (as before) plus `monthView`; read and write `Prefs.mainView` only.
- Highlights live in `Prefs.highlights`; the UI goes through `data/HighlightBook` (draft, undo). The days read
  `HighlightBook.shown`, so a draft shows before it is saved.
- Widget (`widget/`): RemoteViews with the days as one picture per appearance and size, under five touch areas. Every
  setting or data the picture depends on has to end in `app.widgets.refresh()`: the app does it when it leaves the screen, a
  content-trigger job when a calendar changes, an alarm (non-waking) at the next event's end and at midnight. No
  `updatePeriodMillis` on purpose. `CalendarStore.peek` reads just its days without the month cache.
  A launcher inflates only `@RemoteView` classes (no plain `View`; `WidgetLayoutTest`), and puts new views on top of the old
  ones: set every part's visibility both ways (`Widgets.base`). `widget_preview.png` (light, night) is the picker's picture,
  cut from an emulator with made-up events.
  The widget starts the process without a launch: nothing in `Application.onCreate` may count one (`Usage.start` runs from
  `MainActivity`).
- The canvas reads its state in the draw phase only; nothing may recompose while a finger slides. The hours'
  column is `TimelineRenderer.gutterDp` (grows with the font size): subtract it before turning an x into a day.
- Layout goes by the window's width (`core/WindowLayout`), never by the device; under 600 dp is the phone and stays as
  it is: compare phone renders before and after a change.
- Touch: a slide is relative to the open day (`core/SlideTouch`; in the month `core/GridSlide`), a tap is the day drawn at touch-down. Never turn a
  sliding finger's x into a day (owner, 2026-12-30). Injected touches need `TOOL_TYPE_FINGER`, or they count as a pen.
- Android ends a hover (Exit) around every wheel notch and just before a pen touches down. `TimelineCanvas` ignores the
  first and `TimelineModel` waits 0.15 s before closing; don't close a day on a bare Exit.
- Injected input (`uiAutomation`) is one device, so a pen and a palm can't overlap in a test; `/system/bin/uinput` can.
- Preference keys, `Feature` ids and `SavedView` are file formats: add, never rename.
- The icon is drawn by `scripts/make-icon.swift` (same art as the Mac's); don't edit the PNGs.
