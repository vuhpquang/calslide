# CalSlide macOS Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A read-only macOS calendar viewer whose month/week/year timeline slides open the day under the pointer, reading every calendar through EventKit.

**Architecture:** A Swift package in `macos/` with a pure `CalSlideCore` library (day indexing, zoom/pan model, column + event + tile layout, all unit-tested and benchmarked) and a `CalSlide` app (EventKit/fixture data source, an AppKit canvas view that draws header + columns + events in one pass so headers can never drift from columns, SwiftUI window chrome, app-shell for About/Settings/updates).

**Tech Stack:** Swift 6 language mode, swift-tools 6.0, macOS 26+, SwiftUI + AppKit, EventKit, XCTest, app-shell (`Vendor/app-shell`).

**Spec:** `docs/superpowers/specs/2026-11-29-calslide-design.md`

## Global Constraints

- **Look:** direction C "Horizon" (owner, 2026-11-29): `DESIGN.md` is binding for every UI task; tokens only from `DesignSystem/Theme.swift`.

- Repo `vuhpquang/calslide` (public), branch `main`, macOS package in `macos/`, app-shell submodule at `macos/Vendor/app-shell`.
- Bundle id `com.vuhpquang.calslide`; app name `CalSlide`; release tag `vX.Y.Z` marked Latest; asset `CalSlide.dmg`.
- Signing identity `CalSlide Self-Signed`, backup `~/.config/calslide-signing/` (never committed, never printed).
- Platform floor `.macOS("26.0")`; universal binary (arm64 + x86_64).
- **Read-only:** no `EKEventStore.save`/`remove`/`commit` anywhere (a test greps the sources).
- No network except app-shell's updater. No real calendar data in snapshots, README or portfolio.
- Author identity exactly as `.claude/rules/app-shell.md`; `firstYear: 2026`; `whatsNew: .automatic`.
- UI copy English, sentence case, no trailing periods on labels.
- Every commit: `git config user.email vuhpquang@gmail.com`, conventional message, `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Never launch/quit the owner's `/Applications` copies; preview install only at the end.
- Defaults domain: release = `.standard`; DEBUG = suite `com.vuhpquang.calslide.debug`; snapshot = throwaway suite `com.vuhpquang.calslide.snapshot` (wiped at start).

## Review Focus

1. **DST and time zone edges:** a day is 23 or 25 hours on DST change days; day indexing and timed-event y positions must use `Calendar`, not `86400` arithmetic → test in Task 2 and Task 4.
2. **Events crossing midnight / multi-day timed events:** a 22:00–02:00 event shows in both days, clipped → test in Task 4.
3. **Empty and huge data:** no calendars, access denied, an empty month, and a year with 3,000 events must all render without layout errors or frame drops → tests in Task 4 (perf) and Task 5 (empty/denied source).
4. **Zoom at the clamps and pointer at the edge:** zooming past 7 or 366 days, or with the pointer at x=0 or x=width, must not jump the visible date → test in Task 2.
5. **Hidden calendar or deleted event while its popover/hover is open:** a refetch must close the popover/card, not crash → test in Task 5 (`CalendarStore` drops selection whose event vanished).

---

### Task 1: Repository, package skeleton, app-shell window

**Files:**
- Create: `README.md`, `LICENSE` (MIT, `Copyright (c) 2026 Ha Phung Quang Vu`), `.gitignore` (`.build/ build/ .swiftpm/ .build-bench/ *.o *.d *.dia`), `CLAUDE.md` (shape of `projects/app-depot/CLAUDE.md` macOS section + LaunchApp's signing notes), `docs/superpowers/specs/2026-11-29-calslide-design.md`, `docs/superpowers/plans/2026-11-29-calslide-macos.md`
- Create: `macos/Package.swift`, `macos/VERSION` (`0.0.0`), `macos/Sources/CalSlideCore/CalSlideCore.swift`, `macos/Sources/CalSlide/App/CalSlideApp.swift`, `macos/Sources/CalSlide/App/AppShell+CalSlide.swift`, `macos/Sources/CalSlide/App/Defaults.swift`, `macos/Sources/CalSlide/Resources/Info.plist`
- Create: `macos/Tests/CalSlideCoreTests/SmokeTests.swift`, `macos/Tests/CalSlideTests/ReadOnlyTests.swift`

**Interfaces:**
- Produces: `AppIdentity.calSlide`, `Updater.shared` (matcher `.dmg`, `UserDefaultsUpdateSettings(defaults: CalSlideDefaults.store)`), `WhatsNewTracker.shared`, `CalSlideDefaults.store: UserDefaults`.

- [ ] **Step 1:** `git init -b main`, set local `user.email vuhpquang@gmail.com`, `git remote add origin https://github.com/vuhpquang/calslide.git`, `git submodule add https://github.com/vuhpquang/app-shell.git macos/Vendor/app-shell`.
- [ ] **Step 2:** `Package.swift` like App Depot's: targets `CalSlideCore` (Foundation only), executable `CalSlide` (depends on core + `AppShellCore`, `UpdaterKit`, `AboutKit`, `SettingsKit`; `exclude: ["Resources"]`; links `EventKit`), test targets `CalSlideCoreTests`, `CalSlideTests`; `swiftLanguageModes: [.v6]`.
- [ ] **Step 3:** `Info.plist`: `CFBundleIdentifier com.vuhpquang.calslide`, `CFBundleName CalSlide`, `CFBundleShortVersionString 0.0.0`, `CFBundleVersion 0`, `LSMinimumSystemVersion 26.0`, `NSCalendarsFullAccessUsageDescription` = "CalSlide shows the events from your calendars. It never changes them.", `NSHumanReadableCopyright` = "© 2026 Ha Phung Quang Vu", `CFBundleIconFile AppIcon`.
- [ ] **Step 4:** `AppIdentity.calSlide` = name "CalSlide", tagline "Slide through your whole calendar at a glance", repo "vuhpquang/calslide", firstYear 2026, whatsNew `.automatic`. App: `Window("CalSlide", id: "main")` with a placeholder view, `.defaultSize(width: 1180, height: 720)`; `Settings { SettingsShell(app: .calSlide, updater: .shared, panes: [], …) }`; commands `About CalSlide`, `Check for Updates…`, What's New item (copy App Depot's `AppCommands`).
- [ ] **Step 5:** Write `ReadOnlyTests.testSourcesNeverWriteToEventStore`: walks `Sources/` and asserts no file contains `.save(`, `.remove(`, `.commit(` on a line that also mentions `store`/`EKEventStore`. `SmokeTests` asserts `CalSlideCore.version` exists.
- [ ] **Step 6:** Run `cd macos && swift build && swift test`. Expected: build OK, 2 tests pass.
- [ ] **Step 7:** Commit `chore: bootstrap CalSlide macOS package with app-shell`, push `main`. In the hub: `git submodule add https://github.com/vuhpquang/calslide.git projects/calslide`, commit `chore: add calslide submodule`.

### Task 2: Day indexing and the zoom/pan model

**Files:**
- Create: `macos/Sources/CalSlideCore/DayIndexer.swift`, `macos/Sources/CalSlideCore/TimeSpan.swift`
- Test: `macos/Tests/CalSlideCoreTests/DayIndexerTests.swift`, `TimeSpanTests.swift`

**Interfaces:**
- Produces:
  - `struct DayIndexer: Sendable { init(calendar: Calendar); func index(of date: Date) -> Int; func startOfDay(_ day: Int) -> Date; func dayRange(_ day: Int) -> Range<Date>; func components(_ day: Int) -> DateComponents; var firstWeekday: Int }` — day 0 = 2001-01-01 in `calendar.timeZone`.
  - `struct TimeSpan: Codable, Equatable, Sendable { var start: Double /* fractional day index of the left edge */; var dayCount: Double; static let minDays = 7.0, maxDays = 366.0; var end: Double; func zoomed(by factor: Double, anchor: Double /* 0…1 across the width */) -> TimeSpan; func panned(byDays: Double) -> TimeSpan; func paged(_ direction: Int) -> TimeSpan; func centered(on day: Int) -> TimeSpan; static func month(containing day: Int, indexer: DayIndexer) -> TimeSpan; var visibleDays: ClosedRange<Int> }`

- [ ] **Step 1: Failing tests:**
  - `testIndexRoundTripsAcrossDST`: with `TimeZone(identifier: "Europe/Berlin")`, `index(startOfDay(d)) == d` for every day of 2026; `dayRange` of 2026-03-29 is 23 h, of 2026-10-25 is 25 h.
  - `testZoomKeepsAnchorDate`: span(start 100, 30 days), `zoomed(by: 0.5, anchor: 0.25)` → dayCount 15, and the date under the anchor (`start + 0.25*dayCount`) is unchanged (±1e-9).
  - `testZoomClamps`: factor 0.01 → dayCount 7; factor 100 → 366; anchor stays put at the clamps; anchor 0 and 1 keep the left/right edge date.
  - `testPagedMovesByWholeSpan`: `paged(1).start == start + dayCount`.
  - `testMonthContaining`: for 2026-12-17, start = index(2026-12-01), dayCount 31.
- [ ] **Step 2:** Run `swift test --filter CalSlideCoreTests` → FAIL (types missing).
- [ ] **Step 3:** Implement. Zoom: `newCount = clamp(dayCount*factor)`; `newStart = anchorDate - anchor*newCount`.
- [ ] **Step 4:** Tests pass.
- [ ] **Step 5:** Commit `feat(core): day indexer and zoom/pan model`.

### Task 3: Column layout (Slide/Click) and the month tile grid

**Files:**
- Create: `macos/Sources/CalSlideCore/ColumnLayout.swift`, `macos/Sources/CalSlideCore/TileLayout.swift`
- Test: `ColumnLayoutTests.swift`, `TileLayoutTests.swift`

**Interfaces:**
- Consumes: `TimeSpan`, `DayIndexer`.
- Produces:
  - `enum Interaction: String, Codable, Sendable { case slide, click }`
  - `struct Column: Equatable, Sendable { let day: Int; let x: Double; let width: Double }`
  - `struct ColumnLayout { static func columns(span: TimeSpan, width: Double, focus: Double? /* fractional day under pointer (slide) or opened day (click) */, progress: Double /* 0…1 */, openWidth: Double, interaction: Interaction) -> [Column] }`
  - `struct MonthGrid: Equatable { let month: DateComponents; let weeks: [[Int]] /* 4–6 rows × 7 day indices */ ; static func make(containing day: Int, indexer: DayIndexer) -> MonthGrid }`
  - `struct Tile: Equatable { let day: Int; let row: Int; let col: Int; let rect: CGRect /* use a Foundation-only Rect struct if CGRect pulls CoreGraphics; CoreGraphics is allowed in core */ ; let inMonth: Bool }`
  - `enum TileLayout { static func tiles(grid: MonthGrid, size: CGSize, focus: (row: Int, col: Int)?, progress: Double, openScale: Double, interaction: Interaction) -> [Tile] }` — runs the 1D weight distribution on columns and rows.

Algorithm (not determined by the tests, decided here): each visible day gets weight `1 + E·p·g(d)` where `g(d) = exp(-(d−focus)²/(2σ²))`, σ = 0.9 days for `.slide`, σ → 0 (only the focus day, `g = 1` for `floor(focus)`, else 0) for `.click`; widths = `width · weight / Σweight`. Solve `E` in closed form so the focus column's width equals `min(openWidth, width·0.6)` at `p = 1`; `E = 0` when `openWidth ≤ width/dayCount`. Fractional `span.start` shifts every x by `−frac(start)·firstWidth`. Return only columns intersecting `[0, width]`.

- [ ] **Step 1: Failing tests:**
  - `testUniformWhenNoFocus`: 30-day span, width 1200, focus nil → 30 columns, each width 40, x = 40·i.
  - `testWidthsAlwaysSumToWidth`: for focus in {0.2, 15.5, 29.9}, progress in {0, 0.3, 1}, both interactions, Σwidths (clipped to the view) == 1200 ±0.01.
  - `testSlideOpensFocusToOpenWidth`: focus 15.5, progress 1, openWidth 260 → column of day `start+15` has width 260 ±0.5; widths decrease monotonically moving away on each side.
  - `testClickOpensOnlyFocusDay`: `.click`, focus 15 → that column 260, all others equal.
  - `testProgressZeroIsUniform`: progress 0 == the nil-focus result.
  - `testNoExpansionWhenAlreadyWide`: 7-day span, width 2100, openWidth 260 → uniform 300.
  - `testMonthGridDecember2026`: with firstWeekday 2 (Monday) → 5 rows, first cell = 2026-11-30, `inMonth` false for it.
  - `testTileSlideGrowsRowAndColumn`: focus (2,3), progress 1, openScale 2 → tile (2,3) is the widest in its row and tallest in its column; all tiles exactly cover `size`.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Implement as above.
- [ ] **Step 4:** Tests pass.
- [ ] **Step 5:** Commit `feat(core): slide/click column layout and month tiles`.

### Task 4: Events, event layout, overlaps, level of detail, perf budget

**Files:**
- Create: `macos/Sources/CalSlideCore/CalEvent.swift`, `EventLayout.swift`, `DetailLevel.swift`
- Test: `EventLayoutTests.swift`, `PerfTests.swift`

**Interfaces:**
- Produces:
  - `struct CalendarInfo: Identifiable, Hashable, Sendable { let id: String; let title: String; let color: RGBA; let sourceID: String; let sourceTitle: String }`, `struct RGBA: Hashable, Sendable, Codable { r, g, b, a: Double }`
  - `struct CalEvent: Identifiable, Hashable, Sendable { let id: String /* occurrence id */; let calendarID: String; let title: String; let start: Date; let end: Date; let isAllDay: Bool; let location: String?; let notes: String?; let url: URL?; let attendees: [String]; let externalID: String? }`
  - `struct DayEvents: Sendable { let day: Int; let allDay: [CalEvent]; let timed: [CalEvent] /* sorted: start asc, longer first */ }`
  - `enum EventLayout`:
    - `static func bucket(_ events: [CalEvent], days: ClosedRange<Int>, indexer: DayIndexer) -> [Int: DayEvents]` — a timed event appears in every day it touches (end exclusive).
    - `static func timedFrames(_ day: DayEvents, hours: ClosedRange<Int>, indexer: DayIndexer) -> [TimedFrame]` with `struct TimedFrame: Equatable { let eventID: String; let top: Double; let bottom: Double /* 0…1 of the hour range, clipped */; let lane: Int; let laneCount: Int }`; lanes by greedy first-free column within overlap clusters.
    - `static func overlapping(_ events: [CalEvent]) -> Set<String>` — timed events only, touching end==start is not an overlap.
    - `static func allDayRows(_ events: [CalEvent], visible: ClosedRange<Int>, indexer: DayIndexer) -> [AllDayBar]` with `struct AllDayBar: Equatable { let eventID: String; let firstDay: Int; let lastDay: Int; let row: Int }` (clipped to visible, greedy rows).
  - `enum DetailLevel: Comparable { case density, tick, title, full; static func forColumnWidth(_ w: Double) -> DetailLevel }` — thresholds: `w ≥ 120` full, `≥ 56` title, `≥ 6` tick, else density.

- [ ] **Step 1: Failing tests:**
  - `testOvernightEventInBothDays`: 22:00–02:00 → in day d (top 22/24, bottom 1.0) and d+1 (top 0, bottom 2/24) with hours 0…24.
  - `testDSTDayPositions`: Berlin 2026-03-29, event 03:00–04:00 → top = 2/23 of the day's real duration (positions use real elapsed time over the day's `dayRange`).
  - `testLanes`: A 9–11, B 10–12, C 11–12 → A lane 0, B lane 1, C lane 0, laneCount 2 for all three.
  - `testOverlapIgnoresTouching`: 9–10 and 10–11 → empty set; 9–10:30 and 10–11 → both ids.
  - `testHourRangeClips`: hours 8…20, event 6–9 → top 0, bottom 1/12; event 21–22 → no frame.
  - `testAllDayRows`: 3-day event and an overlapping 1-day event → rows 0 and 1; a bar starting before `visible` is clipped to its lower bound.
  - `testDetailThresholds`: 200→full, 80→title, 10→tick, 3→density.
  - `PerfTests.testYearOfEventsLaysOutWithinBudget`: 3,000 fixture events over 366 days, bucket + timedFrames for all days + overlapping; median of 10 runs < 2 ms in release, < 20 ms in DEBUG (`#if DEBUG`).
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** `swift test --filter CalSlideCoreTests` and `swift test -c release --filter PerfTests` pass.
- [ ] **Step 5:** Commit `feat(core): event bucketing, lanes, overlaps, all-day rows`.

### Task 5: Data — sources, store, preferences

**Files:**
- Create: `macos/Sources/CalSlide/Data/EventSource.swift`, `EventKitSource.swift`, `FixtureSource.swift`, `CalendarStore.swift`, `macos/Sources/CalSlide/App/Prefs.swift`
- Test: `macos/Tests/CalSlideTests/CalendarStoreTests.swift`, `PrefsTests.swift`

**Interfaces:**
- Consumes: `CalEvent`, `CalendarInfo`, `DayIndexer`, `EventLayout.bucket`.
- Produces:
  - `enum CalendarAccess: Sendable { case notDetermined, denied, granted }`
  - `@MainActor protocol EventSource: AnyObject { var access: CalendarAccess { get }; func requestAccess() async -> CalendarAccess; func calendars() -> [CalendarInfo]; func events(in range: Range<Date>) async -> [CalEvent]; var onChange: (@MainActor () -> Void)? { get set } }`
  - `EventKitSource` — `requestFullAccessToEvents`, `predicateForEvents(withStart:end:calendars:)` per call, `EKEventStoreChanged` → `onChange`; occurrence id = `"\(eventIdentifier ?? calendarItemIdentifier)@\(Int(startDate.timeIntervalSince1970))"`; attendees = `name ?? url.absoluteString` stripped of `mailto:`; meeting URL = `event.url` else first `https://` link in notes/location matching zoom.us, meet.google.com, teams.microsoft.com.
  - `FixtureSource(now: Date)` — 6 calendars across 3 sources (iCloud: Personal, Family; Google: Work, Team; Subscriptions: Holidays (all-day), Football), ~120 realistic events per month for ±13 months around `now`, deterministic (seeded generator), includes overlaps, an overnight event, multi-day all-day events. Titles realistic (e.g. "Design review", "Dentist", "Flight to Da Nang"), never "Event 1".
  - `@MainActor @Observable final class CalendarStore { init(source: EventSource, indexer: DayIndexer, prefs: Prefs); private(set) var calendars: [CalendarInfo]; private(set) var access: CalendarAccess; func ensureLoaded(days: ClosedRange<Int>) /* month-granular cache, fetches missing months plus one span each side */; func dayEvents(_ day: Int) -> DayEvents /* hidden calendars filtered */; var selectedEventID: String? /* cleared when the event vanishes after a refetch */; private(set) var revision: Int /* bumps on any change, the canvas redraws on it */; func ensureYearLoaded(_ year: Int) /* for the overview band */; func busyHours(_ day: Int) -> Double /* timed hours of visible calendars, overlaps counted once each */; func allDayColor(_ day: Int) -> RGBA? /* colour of the first all-day event, nil if none */ }`
  - `@MainActor @Observable final class Prefs { init(defaults: UserDefaults); var view: ViewMode (.timeline/.tiles), interaction: Interaction, interactionChosen: Bool, timeSlots: Bool, span: TimeSpan?, hiddenCalendars: Set<String>, hourStart: Int (0), hourEnd: Int (24), weekNumbers: Bool, sidebarVisible: Bool }` — keys `calslide.view`, `calslide.interaction`, `calslide.interactionChosen`, `calslide.timeSlots`, `calslide.span`, `calslide.hiddenCalendars`, `calslide.hourStart`, `calslide.hourEnd`, `calslide.weekNumbers`, `calslide.sidebarVisible`. Defaults: timeline, `interaction = reduceMotion ? .click : .slide` unless `interactionChosen`, **timeSlots false** (direction C, owner 2026-11-29: days stacked by default), span = month containing today.

- [ ] **Step 1: Failing tests** (with a `StubSource` in the test target):
  - `testFetchesWholeMonthsOnce`: `ensureLoaded` twice for overlapping ranges → the stub sees each month range requested once.
  - `testHiddenCalendarFiltered`: hide "work" → `dayEvents` has none of its events; `revision` bumped.
  - `testChangeRefetchesAndDropsVanishedSelection`: select event X, stub removes X and fires `onChange` → after refetch `selectedEventID == nil`.
  - `testDeniedAccessHasNoEvents`: stub access `.denied` → `calendars` empty, `dayEvents` empty, no fetch calls.
  - `testNewCalendarVisibleByDefault`: a calendar appearing after launch is not in `hiddenCalendars`.
  - `PrefsTests.testRoundTripAllKeys` (suite name per test, removed after) and `testReduceMotionDefaultsToClickOnlyWhenNotChosen`.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Implement (EventKit fetch off the main actor via a detached task holding the store; results hop back).
- [ ] **Step 4:** `swift test` all green, `ReadOnlyTests` still green.
- [ ] **Step 5:** Commit `feat(data): EventKit and fixture sources, cached calendar store, prefs`.

### Task 6: DESIGN.md and the main window direction (owner picks) — DONE: direction C, DESIGN.md + Theme.swift

**Files:**
- Create: `DESIGN.md` (template `.claude/templates/DESIGN.md`, passes `scripts/check-design-md.py`), `macos/Sources/CalSlide/DesignSystem/Theme.swift`

- [ ] **Step 1:** Run the hub skill `design-define` for CalSlide: own accent colour and name-free identity (not Timeslide's), tokens for spacing/radius/motion (slide duration and curve, hover-card delay), type styles, event block styles at each `DetailLevel`, light + dark.
- [ ] **Step 2:** Run `design-directions` for the main window with real fixture content: three directions, rendered. **Stop and let the owner pick.** Record the pick in `DESIGN.md`.
- [ ] **Step 3:** `Theme.swift` holds those tokens (colours resolve per appearance via `NSColor(name:dynamicProvider:)`).
- [ ] **Step 4:** Commit `docs: DESIGN.md and main window direction`.

### Task 7: Timeline canvas

**Files:**
- Create: `macos/Sources/CalSlide/Timeline/OverviewBand.swift` (NSView: the year overview band of DESIGN.md §5 — one bar per day by `busyHours`, all-day mark by `allDayColor`, month labels, now tick, accent span outline; click/drag centres the span there), `macos/Sources/CalSlide/Timeline/TimelineCanvas.swift` (NSView), `TimelineRenderer.swift` (draws into a `CGContext` from a value snapshot), `TimelineInput.swift` (scroll/pinch/keys/hover → model), `TimelineModel.swift`, `HoverCard.swift`, `EventDetailPopover.swift`, `TimelineRepresentable.swift`
- Test: `macos/Tests/CalSlideTests/TimelineModelTests.swift`

**Interfaces:**
- Consumes: `ColumnLayout`, `EventLayout`, `DetailLevel`, `CalendarStore`, `Prefs`, `Theme`.
- Produces: `@MainActor @Observable final class TimelineModel { var span: TimeSpan; var hoverDay: Double?; var openDay: Int?; var progress: Double; func scroll(dx: Double, dy: Double, at x: Double, width: Double, precise: Bool); func magnify(_ m: Double, at x: Double, width: Double); func key(_ k: TimelineKey); func hover(x: Double?, width: Double); func click(x: Double, y: Double) -> ClickResult; func overviewSelect(fraction: Double, year: Int) }`, `enum TimelineKey { case left, right, today, zoomIn, zoomOut, escape }`, `enum ClickResult { case none, toggledDay(Int), event(String) }`.

Decided here: one `NSView` with `wantsLayer` and `layerContentsRedrawPolicy = .onSetNeedsDisplay`, drawn in `draw(_:)` from a snapshot struct; animation by `displayLink(target:selector:)` driving `progress` toward its target with a critically damped spring (duration token from `DESIGN.md`); the display link stops when settled. The header row (weekday + date) is drawn in the same pass from the same `[Column]`. Text via cached `NSAttributedString` lines per (string, width bucket). Input mapping exactly per spec goal 4: vertical scroll (any device) and pinch → zoom at pointer; horizontal scroll or Shift+wheel → pan; ←/→ page; T today; +/− zoom; Esc closes popover / open day.

- [ ] **Step 1: Failing model tests:**
  - `testOverviewClickCentersSpan`: `overviewSelect(fraction: 0.5, year: 2026)` → span centred on 2026-07-02, dayCount unchanged.
  - `testVerticalScrollZoomsAtPointer`: dy −10 at x = width/4 → dayCount shrinks, date under x unchanged.
  - `testHorizontalScrollPans`: dx 50 with width 1000 and 30 days → start moves by +1.5 days (sign: content follows fingers).
  - `testShiftWheelPans`: mouse wheel dy with shift → pan, not zoom.
  - `testClickModeHoverDoesNotMoveColumns`: `.click`, hover → `progress` stays 0, hover card day set.
  - `testClickTogglesOpenDay`: click same day twice → open, then nil.
  - `testEscapeClosesPopoverThenDay`.
  - `testReduceMotionJumpsProgress`: with reduce motion, slide hover sets progress 1 immediately.
- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement model, then canvas/renderer: now line, all-day row, timed blocks or stacked list (time slots off), overlap red dot (`Theme` danger colour), density bars at `.density`, hour axis labels when time slots are on, ISO/locale week number above each week's first column when `prefs.weekNumbers`, hover card (Click mode, after the hover delay token), detail popover (`NSPopover`, close button + Esc, "Open in Calendar" → `ical://ekevent/<externalID>` if `externalID` exists, else open Calendar.app at that date via `NSWorkspace` + `x-apple-calevent`/fallback to `open -a Calendar`).
- [ ] **Step 4:** `swift test` green; manual debug run `CALSLIDE_FIXTURES=1 swift run CalSlide` (fixture source in DEBUG) — slide, zoom and pan feel smooth.
- [ ] **Step 5:** Frame bench: `CALSLIDE_BENCH=1` (DEBUG flag in a release build, like LaunchApp's) sweeps the hover across a 31-day month 3× and logs p50/p95 frame time; p95 must be < 8.3 ms. Record the numbers in `CLAUDE.md`.
- [ ] **Step 6:** Commit `feat(timeline): sliding timeline canvas with zoom, pan, hover and details`.

### Task 8: Tiles view

**Files:**
- Create: `macos/Sources/CalSlide/Tiles/TilesCanvas.swift`, `TilesRenderer.swift`
- Modify: `TimelineModel.swift` (month navigation when `prefs.view == .tiles`)
- Test: add to `TimelineModelTests.swift`

- [ ] **Step 1: Failing tests:** `testTilesArrowsMoveByMonth` (← from Dec 2026 → Nov 2026); `testTilesZoomDisabled` (`zoomIn` no-op); `testSwitchingViewsKeepsMonth` (Timeline at mid-March → Tiles shows March; back → same span).
- [ ] **Step 2:** FAIL. **Step 3:** Implement with `TileLayout` (Slide grows the hovered row+column with the same spring; Click opens a tile in place), time slots on = events by hour inside the tile, off = stacked; same hover card/popover components. **Step 4:** green. **Step 5:** Commit `feat(tiles): month tiles view`.

### Task 9: Window chrome, sidebar, Settings, menus, permission states

**Files:**
- Create: `macos/Sources/CalSlide/UI/MainView.swift`, `HeaderToggles.swift`, `CalendarSidebar.swift`, `AccessStateView.swift`, `Settings/GeneralPane.swift`, `Settings/CalendarsPane.swift`, `App/ViewCommands.swift`
- Modify: `App/CalSlideApp.swift`

- [ ] **Step 1:** `MainView`: `NavigationSplitView` (sidebar collapsible, ⌘⌥S, visibility persisted) + detail = canvas; toolbar: title "December 2026" style label, ‹ › Today, three segmented toggles (View: Timeline/Tiles, Interaction: Slide/Click, Time slots toggle), zoom − +. Toggling Interaction sets `interactionChosen = true`.
- [ ] **Step 2:** `CalendarSidebar`: calendars grouped by `sourceTitle`, checkbox tinted with the calendar colour, "Show all" / "Hide all" per group.
- [ ] **Step 3:** `AccessStateView`: `.notDetermined` → explanation + "Allow access" (calls `requestAccess`); `.denied` → what happened + "Open Privacy Settings" (`x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars`). Empty calendars → "No calendars yet" + how to add accounts in System Settings → Internet Accounts.
- [ ] **Step 4:** Settings panes General (default interaction picker, hour range two steppers with start < end, week numbers toggle) and Calendars (same list as sidebar); `SettingsShell` order General, Calendars, Updates, About.
- [ ] **Step 5:** `ViewCommands`: Timeline ⌘1, Tiles ⌘2, Slide/Click ⌘⇧I, Time Slots ⌘⇧T, Zoom In ⌘+, Zoom Out ⌘−, Today ⌘T (plain T handled by the canvas), Show/Hide Sidebar ⌘⌥S.
- [ ] **Step 6:** Window frame autosave name `CalSlideMain`; `Prefs.span` saved on change (debounced 0.5 s).
- [ ] **Step 7:** `swift build && swift test`; debug run with fixtures and with real EventKit (owner's machine, read-only) to confirm permission prompt and live update. Commit `feat(ui): window chrome, sidebar, settings, menus`.

### Task 9b: Owner tweaks — today highlight, accent colour, in-calendar hour range, more settings

Spec goals 14–17 (owner, 2026-11-29).

**Files:**
- Create: `macos/Sources/CalSlide/Settings/AppearancePane.swift`, `macos/Sources/CalSlide/DesignSystem/AccentChoice.swift`
- Modify: `App/Prefs.swift`, `DesignSystem/Theme.swift`, `Timeline/TimelineRenderer.swift`, `Timeline/TilesRenderer.swift`, `Timeline/TimelineInput.swift`, `Timeline/TimelineModel.swift`, `Timeline/OverviewBand.swift`, `Settings/GeneralPane.swift`, `App/CalSlideApp.swift`, `App/AppShell+CalSlide.swift`, `UI/Snapshot.swift`, `DESIGN.md`
- Test: `Tests/CalSlideTests/PrefsTests.swift`, `TimelineModelTests.swift`, new `AccentChoiceTests.swift`

**Interfaces / decisions:**
- New Prefs keys (persisted, decode with defaults): `calslide.today.border` (true), `calslide.today.background` (true), `calslide.today.badge` (true), `calslide.accent` (String: preset id `teal`|`blue`|`indigo`|`orange`|`pink`|`graphite`|`system`, or `custom:#RRGGBB`; default `teal`), `calslide.firstWeekday` (0 = system, 1 = Sunday, 2 = Monday, 7 = Saturday), `calslide.timeFormat` (`system`|`h12`|`h24`), `calslide.shadeWeekends` (true), `calslide.showOverview` (true), `calslide.launchShows` (`thisMonth`|`lastPlace`, default `lastPlace`).
- `enum AccentChoice { static func parse(_:) ; func colors() -> (light: NSColor, dark: NSColor) }`: presets have a light and a dark value (teal = the DESIGN.md pair); custom derives dark by raising lightness so contrast on the dark window background ≥ 3:1; `system` = `NSColor.controlAccentColor`. `Theme.accent` / `onAccent` / `accentSoft` resolve from the current choice (dynamic NSColor reading a main-actor current value); every palette cache invalidates when the accent changes (redraw).
- Today highlight: border = `Theme.Size.todayBorder` (1.5 pt) accent stroke around today's column (Timeline, inset by the card radius, rounded `Radius.card`) and today's tile (Tiles); background = accent at `Theme.todayWashAlpha` (light 0.07 / dark 0.14) under the events; badge = the existing date badge (when off, the date is drawn in accent colour, semibold). All three combine; with all off, today is only the accent date colour.
- In-calendar hour range (Timeline and Tiles with time slots on): two handles (capsules `Theme.Size.hourHandle` 28×6 pt) in the hour gutter at the top and bottom of the range; drag vertically → `prefs.hourStart/hourEnd` in whole hours, clamped 0…24, end − start ≥ 4; cursor `resizeUpDown`; live redraw; double-click a handle → 0–24. Keyboard alternative: View menu "Hour Range" submenu (Earlier Start ⌥↑, Later Start ⌥↓, Earlier End ⌥⇧↑, Later End ⌥⇧↓, Reset). Model: `TimelineModel.dragHourHandle(_ which: HourHandle, toY: Double, height: Double)`, `resetHourRange()`.
- Settings: panes become General (default interaction, on launch shows, first day of week, time format, hour range From/To, week numbers), **Appearance** (accent colour: preset swatches row + custom ColorPicker + System; Today: Border, Background, Date badge; Shade weekends; Show year overview), Calendars, Updates, About. AppIdentity accent = teal (About/Settings links).
- First day of week feeds `MonthGrid` and the week numbers (override `indexer.firstWeekday` via a parameter, keep ONE `DayIndexer`). Time format feeds every time label (event times, hour labels, popovers).
- Tests first: Prefs round-trip of every new key + defaults; `AccentChoice.parse` (presets, `custom:#1E90FF`, garbage → teal) and dark-contrast rule; hour-handle drag (snaps to hours, ≥ 4 h, clamps, double-click reset); launchShows `thisMonth` ignores a saved span; first weekday Monday vs Sunday changes `MonthGrid` first column.
- Snapshot adds `settings-appearance`, `today-styles` (border+background+badge on, light + dark), `accent-orange`, `hour-handles`. One design-check render of each touched view in light + dark.
- Commit: `feat(ui): today highlight, accent colour, in-calendar hour range, more settings`.

### Task 10: Snapshot mode, polish, design check

**Files:**
- Create: `macos/Sources/CalSlide/UI/Snapshot.swift`
- Modify: `App/CalSlideApp.swift` (AppDelegate: `CALSLIDE_SNAPSHOT=<dir>` → accessory policy, render, exit)

- [ ] **Step 1:** Snapshot renders with `FixtureSource(now: 2026-12-09 10:30 local)`, light + dark, at 1180×720 (window size) plus settings panes at their own size: `timeline-month-slots`, `timeline-month-stacked`, `timeline-slide-open`, `timeline-click-card`, `timeline-week`, `timeline-year`, `tiles`, `tiles-slide`, `detail-popover`, `access-denied`, `access-request`, `settings-general`, `settings-calendars`, `settings-updates`, `settings-about`, and the About window at its natural size.
- [ ] **Step 2:** `design-refine polish`, then `design-check` loop (max 3 rounds) on those images against `DESIGN.md` and `.claude/rules/design.md`.
- [ ] **Step 3:** Commit `feat: snapshot mode` and any polish commits (`style: …`).

### Task 11: Icon, build, signing, release script, docs, hub wiring, preview

**Files:**
- Create: `macos/scripts/make-icon.swift`, `macos/scripts/make-signing-identity.sh` (copy of App Depot's with `CalSlide Self-Signed` / `~/.config/calslide-signing`), `macos/scripts/release-requirement.txt`, `macos/build.sh`, `macos/scripts/release.sh`, `macos/scripts/dmg-settings.py`, `macos/scripts/make-dmg-background.swift`, `macos/packaging/dmg-background.png`
- Modify: `CLAUDE.md`, `README.md`; hub: `CLAUDE.md` (projects table), `.claude/rules/app-shell.md` (who-uses table), `.claude/rules/app-depot.md` (macOS depot list), `.claude/rules/git.md` (push table: calslide `main` allowed), `docs/app-depot-apps.json` (entry `calslide`, `managed`, assetPattern `CalSlide.dmg`, tagPattern `v*`), `docs/project-ideas.md` (DayFlow → superseded by CalSlide); portfolio `src/data/projects.ts` + `public/app-icons/calslide.png` + fixture screenshots.

- [ ] **Step 1:** Icon drawn by `make-icon.swift` (CalSlide's own mark: sliding day columns, accent from `DESIGN.md`), output `macos/Sources/CalSlide/Resources/AppIcon.png` 1024 px; build.sh makes the `.icns`.
- [ ] **Step 2:** Run `make-signing-identity.sh` once; write the designated requirement to `release-requirement.txt` (`identifier "com.vuhpquang.calslide" and certificate leaf = H"<sha1>"`).
- [ ] **Step 3:** `build.sh` and `release.sh` = LaunchApp's, paths under `macos/`, version in Info.plist (+ `macos/VERSION`), tag `v$VERSION`, `--latest`, asset `CalSlide.dmg`, checks the designated requirement from the file, quits/installs `com.vuhpquang.calslide`.
- [ ] **Step 4:** `cd macos && ./build.sh` → `codesign --verify --deep --strict build/CalSlide.app` OK; `codesign -d -r-` matches `release-requirement.txt`.
- [ ] **Step 5:** Docs: `CLAUDE.md` (commands incl. snapshot/bench/fixtures env vars, layout, gotchas, releasing, "don't run gitnexus here"), README (what it is, screenshots from snapshots, privacy line: read-only, nothing leaves the Mac, author footer).
- [ ] **Step 6:** Hub wiring per Files list; portfolio entry EN + VI with real snapshot screenshots, `npm test && npx tsc --noEmit && npm run lint && npm run build`, push portfolio `master`, bump its pointer. (`depot-publish.sh calslide --meta` runs at the first real release, not now.)
- [ ] **Step 7:** Preview install: `cd macos && DRY_RUN=1 INSTALL=1 scripts/release.sh 0.1.0`, open it once to trigger the Calendars permission prompt for the owner.
- [ ] **Step 8:** Commit each piece (`chore(release): build, signing and release scripts`, `docs: …`), push `main`, bump the hub pointer `chore: bump calslide submodule`, `npx gitnexus analyze` in the hub.
