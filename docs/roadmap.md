# CalSlide roadmap

What comes next for CalSlide. Each feature below goes through
`project-feature` (brainstorm → spec → plan → build → design-check → preview install) when picked up;
the notes are the owner's words plus what is already known, not a design.

CalSlide stays **read-only** (owner's choice, 2026-11-29): no feature here writes to a calendar or to
another app's data.

## 0.1.1 — gaps left in 0.1.0 (closed in 0.4.1, 2026-12-29)

- ~~Today's wash hidden under the open card~~ — fixed in 0.4.1: the open day keeps today's background, or its
  highlight's tint.
- ~~The hour gutter lies over the first column~~ — fixed in 0.4.1: with time slots on, the Timeline's hours have a
  column of their own.
- ~~About links in the system link blue~~ — fixed in app-shell 0.3.2, bumped here in 0.4.1.
- ~~Remember the sidebar's width across launches~~ — already worked: AppKit's split view autosave restores it
  (checked on a debug build: relaunched open, hidden and shown again).
- ~~`⌘+` / `⌘=`~~ — work: checked on a debug build with key events sent to its own window, plus tests.
- ~~Calendar access granted in System Settings while the app runs~~ — covered by tests on a made-up source and by
  reading the code; the real switch is in the list below.
- **Open in Calendar** sent the wrong identifier, and no date for a repeating event. 0.4.1 builds the same link
  EventKit makes (`CalSlideCore/CalendarAppLink`, macOS 27.3); not yet tried on a real event.
- The 0.2.0 leftovers (done-task patch, feed re-reads, full refetch, zone/locale restart, the ZenTask
  toggle race, URL-unsafe ids) were fixed in 0.3.0.

### Still to try by hand (needs the owner)

- Slide, zoom and swipe on a trackpad and on a Logitech mouse, with time slots on too (the zoom now starts after
  the hour column).
- **Open in Calendar** on a real event: a single one, one of a repeating series, an all-day one.
- Turn CalSlide off and on in System Settings → Privacy & Security → Calendars while it runs.

## Next phase — owner's requests (2026-11-30)

1. ~~Light / Dark / System appearance~~ — done in 0.2.0.
2. ~~Working hours highlight~~ — done in 0.2.0 (work days + hours, days off and off-hours shaded).
3. ~~"What's in this day" summary~~ — done in 0.3.0 (direction C "Day ribbon").
4. ~~ZenTask on the calendar~~ — done in 0.2.0 through a local feed file ZenTask writes (no network;
   spec `docs/superpowers/specs/2026-11-30-calslide-0.2.0-design.md`). Not advertised publicly.
5. ~~Custom highlighted days~~ — done in 0.3.0.

## Later

- **Android** (`android/`, first version 0.1.0; spec `docs/superpowers/specs/2026-12-29-calslide-android-design.md`).
  Not there yet, compared with the Mac: month tiles, day summary, highlighted days (approved by the owner on 2026-12-30;
  their logic is ported to `core/`), today's look as options. Those screens and a home screen widget are drawn, and wait for the
  owner's pick: canvas https://claude.ai/artifact/JHXBoRWbttNE9x8VwehcUG. Build order once picked: day summary, highlighted
  days, month grid with the View button, the tablet versions, widget. Accent colour choice: built 2026-12-30, in the next release. Worth asking for: a side agenda on tablets.
  To try by hand on a real phone: the slide's feel and haptics (since 2026-12-30 it goes on from the open day), a pinch, Open in Calendar on a synced event, an
  update installed from inside the app.
  0.2.0 added tablets, S Pen, mouse, trackpad and keyboard. To try on the Galaxy Tab: hovering the S Pen with the hand
  resting on the screen, how smooth a month of time slots is at 90 Hz (only measured on an emulator), DeX windows.
