# CalSlide — design

Date: 2026-11-29 · Status: approved by the owner 2026-11-29 · Owner: Ha Phung Quang Vu

## Intent

CalSlide is a calendar **viewer** for the owner. You see a whole stretch of time (a week up to a
year) at a glance, and you slide over it: the day under the pointer opens up to show its events
while its neighbours narrow. The interaction is modelled on Timeslide (timeslide.io). The model is
how it *behaves*, not how it looks. CalSlide shows every calendar the owner has, without logging in
to anything.

Timeslide's latest release notes, which the owner pasted, are all covered by the Goals below:
- faster view switching and a smoother slide with synced headers
- three toggles instead of a view menu
- Click mode
- zoom from a week to a year
- Reduce Motion means Click
- a close button on details

Its onboarding tour is a non-goal. **The Goals list is the complete v1 scope.**

Platforms: **macOS first**. Android follows as phase 2, with its own short spec later, in the same repo.

## Goals

1. **Main view, Timeline.** Each day is a column and each event a bar in its day.
   - Day headers move in sync with the columns.
   - The visible span runs from 7 days to a whole year.
2. **Three header toggles** replace a view menu:
   - **View:** Timeline / Tiles (a classic month grid).
   - **Interaction:** Slide or Click.
     - *Slide:* the day under the pointer glides open with a soft curve, and its neighbours narrow so
       the total width stays the same.
     - *Click:* nothing moves on hover. Hovering a day shows a card with all its events. Clicking a
       day opens it in place, and clicking it again closes it. Clicking an event opens only that
       event's details.
   - **Time slots:** on means events sit at their exact time on an hour axis. Off means a day's
     events are stacked as a list.
3. **Zoom** is continuous from one week to the whole year: scroll wheel, pinch, or `+` / `−`.
4. **Pan and navigate.**
   - A horizontal two-finger scroll pans through time continuously.
   - `←` / `→` page by one visible span.
   - `T` jumps to today.

   **Input model (my call, settles the wheel conflict):**
   - Vertical scroll from any device (mouse wheel or a two-finger vertical swipe), and pinch, zoom
     anchored at the pointer.
   - Horizontal scroll (a two-finger sideways swipe, or Shift+wheel) pans.
   - Nothing scrolls vertically. With time slots on, the chosen hour range always fits the window
     height, and the Settings hour range is how you get more room per hour.
5. **Tiles specifics (my call):**
   - Tiles shows one calendar month as weeks × 7.
   - `←` / `→` and a horizontal swipe move by a month. Zoom doesn't apply; `+` / `−` are disabled.
   - Slide/Click work as in Timeline, in 2D: in Slide the hovered tile's column and row grow.
   - Time slots on places events vertically by hour inside each tile; off stacks them.
   - Both views share the visible date: switching keeps you on the same month. Zoom belongs to
     Timeline only.
6. **Read-only event details.** A popover shows title, time, calendar, location, notes, attendees and
   the meeting link (Zoom/Meet/Teams). It has an explicit close button (Esc closes it too) and an
   **Open in Calendar** action.
7. **Markers:**
   - a "now" line
   - an all-day row (multi-day events span their days)
   - a red dot on events that overlap another event
8. **Every calendar.** CalSlide reads everything macOS already syncs via EventKit: iCloud, Google,
   Exchange/Outlook, CalDAV and subscribed ICS calendars. It also shows events whose calendar is
   added later.
9. **Calendar visibility.** A collapsible sidebar (⌘⌥S) lists calendars grouped by account, each with
   a checkbox. Colours are the system calendar colours.
10. **Live updates.** A change made in Calendar or on the phone shows up without a manual refresh.
11. **Persistence.** The app remembers across launches:
    - the three toggles
    - the zoom level
    - the visible date
    - whether the sidebar is shown and how wide it is
    - hidden calendars
    - the window frame
12. **Reduce Motion.** When it is on, Click is the default interaction, and Slide (if the owner turns
    it on anyway) opens days without animation.
13. **The family conventions** (`.claude/rules/app-shell.md`):
    - About, Settings, the updater and What's New through app-shell
    - the standard menu items
    - an App Depot catalog entry
    - a portfolio entry

## Owner additions (2026-11-29, after trying the first build)

14. **Today stands out more**, each part switchable in Settings → Appearance: a border around today's column/tile, a background wash, and the date badge.
15. **Accent colour is the owner's choice:** presets plus a custom colour, and "System accent". Default stays teal.
16. **Time-slot range is adjustable in the calendar itself:** with time slots on, drag the top/bottom of the hour range to change the start/end hour (whole hours, at least 4 h); double-click a handle resets to 0–24. The same values as Settings → General.
17. **More settings:** first day of week (System/Monday/Sunday/Saturday), time format (System/12-hour/24-hour), shade weekends, show the year overview, on launch show (this month / where I left off).

## Non-goals (v1)

- Creating, editing, deleting or dragging events, and quick entry. Editing happens in Apple Calendar.
- Reminders / to-dos.
- Pinning a day to compare it with another.
- A second time zone.
- Widgets.
- A menu bar mode.
- An onboarding tour (the app has one user).
- Its own account logins (OAuth, app passwords). EventKit covers it.

## Anti-goals (a failure even if it works)

- **Lag.**
  - The slide or the zoom stutters.
  - Switching a toggle takes noticeably long. Timeslide's ~0.3 s is the thing to beat: the next
    frame should already show the new state.
- **Writes.** CalSlide ever writing to a calendar. No `save` / `remove` calls on `EKEventStore`
  anywhere in the code.
- **Leaks.** Calendar data leaving the Mac. The only network traffic is the app-shell updater.
- **Copying the look.** A window that could be mistaken for a Timeslide screenshot: same colours,
  typography, icon or copy. The interaction is borrowed; the identity is CalSlide's own
  (`.claude/rules/design.md` → Identity).
- **Exposing real data.** The owner's real events appearing in screenshots for the portfolio, the
  README or design checks. Those use fixture data.

## Constraints

- macOS 26+, Swift Package (swift-tools 5.10+), SwiftUI + AppKit, like LaunchApp. The signed `.app`
  and DMG are built by `build.sh` / `scripts/release.sh`, with the self-signed identity like the other
  Swift apps.
- EventKit with full read access (`requestFullAccessToEvents`). `Info.plist` has
  `NSCalendarsFullAccessUsageDescription`. If access is denied, the app shows a calm empty state that
  explains why and has a button to open System Settings → Privacy & Security → Calendars.
- app-shell (`Vendor/app-shell`) from the first commit: AppShellCore, UpdaterKit, AboutKit,
  SettingsKit. CalSlide is a window app, so `whatsNew: .automatic`.
- Hub design loop: a `DESIGN.md` before UI work, `design-directions` for the main window (the owner
  picks one of three), and `design-check` in light and dark.
- Week start, date formats and hour format follow the system locale. Times are shown in the system
  time zone.

## Approaches considered

- **A — native per platform (picked by the owner).** One repo, `macos/` now and `android/` later.
  - macOS: Swift + EventKit. Android: Kotlin + Compose + `CalendarContract`.
  - The layout math (a few hundred lines) is written twice. Each side gets the smoothest native
    rendering and the hub's existing tooling: app-shell, release scripts, snapshot modes.
- **B — Kotlin Multiplatform shared core (like ZenTask).** Shares the layout math. The price is
  Gradle, a JDK and a Kotlin framework in the Mac build, plus a Swift↔Kotlin crossing on every frame
  of the slide. Too much cost for little shared code.
- **Dropped:** Compose Multiplatform or Tauri/web for both. They are not native on the Mac, EventKit
  is awkward to reach, and app-shell is not available.

## How it is built (decided)

### Repo

`vuhpquang/calslide`, branch `main` (= release branch).

- Bundle id `com.vuhpquang.calslide`.
- Release asset `CalSlide.dmg`, tag `vX.Y.Z`.
- Submodule at `projects/calslide`.
- macOS code at the repo root's `macos/` folder (Package.swift there). `android/` comes in phase 2.

### Targets

- **`CalSlideCore`** (pure Swift, no AppKit/EventKit, fully unit-tested). It holds:
  - `CalEvent` value type (id, calendarId, title, start, end, isAllDay, location, notes, url,
    attendees) and `CalendarInfo` (id, title, colour, account/source)
  - `TimeSpan` / zoom model: visible start date + visible day count, continuous 7…366, clamped,
    zoom anchored at the pointer's date
  - **column layout:** for a given width, visible span, mode, hovered/open day and animation
    progress, returns each day's x and width
    - Slide = a smooth falloff around the hovered day
    - Click = equal widths except an opened day
    - total width is constant
  - **event layout** inside a day:
    - time slots on: y from minutes, overlapping events in side-by-side lanes
    - time slots off: an ordered stack
    - all-day / multi-day rows
  - overlap detection, which drives the red dot
  - **level of detail:** what a column can show at its current width (full block with time and
    title → title only → coloured tick → density bar at year zoom)
  - Tiles layout: month grid, weeks × 7, with the same hover/open model in 2D
- **`CalSlide`** (app):
  - `EventSource` protocol with two implementations:
    - `EventKitSource`: read-only. It fetches with `predicateForEvents` per month and caches by
      month, prefetches one span on each side, and refetches on `EKEventStoreChanged`.
    - `FixtureSource`: deterministic fake calendars and events.
  - the rendering view, header, sidebar, details popover, and Settings pages
  - `App/AppShell+CalSlide.swift`

### Snapshot mode

`CALSLIDE_SNAPSHOT=<dir>` runs with `FixtureSource` and writes PNGs of the main states:

- Timeline with slots on and off
- Slide with a day open
- the Click hover card
- Tiles
- year zoom
- the details popover
- the denied-access state

Each is rendered in light and dark at the window's real size. It is used by `design-check`, the
README and the portfolio, so it never touches the owner's real calendars.

### Settings (SettingsShell)

The pages are:

1. **General:** default interaction, the hour range shown when time slots are on (default 0–24,
   always fitted to the window height), and show week numbers.
2. **Calendars:** the same checkboxes as the sidebar.
3. **Updates.**
4. **About.**

There is no "Launch at login", because CalSlide is not a background app.

### Menus

- App menu: About CalSlide, Check for Updates…, Settings… ⌘,, Quit ⌘Q.
- View menu: Timeline ⌘1, Tiles ⌘2, Slide/Click toggle, Time slots toggle, Zoom In/Out (+/−),
  Today (T), Show/Hide Sidebar ⌘⌥S.

### Performance budget, checked by tests and a bench

- The core layout of a year of fixture events (≈3,000) in under 2 ms.
- Hover and slide animation at display refresh rate (120 Hz) with a month of events visible.
- A toggle switch reflected in the next frame.

### Language

UI copy is English only in v1. The hub's other Swift apps don't localize yet.

### Outside the app

- `DESIGN.md` (via `design-define`) and an icon generated by `scripts/make-icon.swift`.
- `CLAUDE.md` shaped like LaunchApp's, and a README.
- An entry in `docs/app-depot-apps.json` (slug `calslide`, macOS, `managed`).
- A portfolio entry (EN + VI, fixture screenshots).
- `docs/project-ideas.md`: CalSlide supersedes the "DayFlow" idea.

## Build order (macOS)

1. Repo, submodule, app-shell, empty window, About/Settings/menus, `DESIGN.md`, icon.
2. `CalSlideCore` with tests and the bench.
3. `EventSource` (EventKit + fixtures), the permission flow, live updates.
4. `design-directions` for the main window: the owner picks a direction.
5. Timeline: Slide/Click, time slots on/off, zoom, pan, synced headers, now line, all-day row,
   overlap dots, details popover.
6. Tiles view.
7. Sidebar, Settings pages, persistence, keyboard, Reduce Motion.
8. `design-refine polish` → `design-check`, docs, release script, catalog and portfolio entries.
   Then a preview install (`DRY_RUN=1 INSTALL=1 scripts/release.sh 0.1.0`); the release waits for
   the owner.

## Builder's calls already made (from the review)

- Signing identity: a new "CalSlide Self-Signed", like the other Swift apps.
- Repo is public, like the other app repos.
- Newly added calendars are visible by default.
- A saved Interaction choice wins over Reduce Motion. Reduce Motion only sets the first-launch
  default and removes the slide animation.
- Single main window.
- Phase 2 Android tags: `android-vX.Y.Z`, not marked Latest (as App Depot does).

## Left to the builder

- The rendering technique: one custom AppKit view with Core Animation layers, or SwiftUI `Canvas`.
  Choose by measuring against the performance budget, not by taste.
- The exact falloff curve, open-day width, animation timing and level-of-detail thresholds. Tune them
  by eye in the snapshot harness, within `DESIGN.md`'s motion tokens.
- How "Open in Calendar" targets the event (an event URL if one works, else open Calendar at that
  date).
- Fixture content: realistic, varied and not placeholder-looking (`.claude/rules/design.md`).
- Phase 2 (Android) gets its own short spec. The same goals apply, reading `CalendarContract`.
