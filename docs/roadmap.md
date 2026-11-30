# CalSlide roadmap

What comes after 0.1.0 (released 2026-11-30). Nothing here is started. Each feature below goes through
`project-feature` (brainstorm → spec → plan → build → design-check → preview install) when picked up;
the notes are the owner's words plus what is already known, not a design.

CalSlide stays **read-only** (owner's choice, 2026-11-29): no feature here writes to a calendar or to
another app's data.

## 0.1.1 — gaps left in 0.1.0

- Remember the sidebar's width across launches (spec goal 11).
- Try by hand, then fix what's off: slide / zoom / swipe on a trackpad and a Logitech mouse, `⌘+` / `⌘=`,
  **Open in Calendar** on a real event, granting calendar access in System Settings while the app runs.
- Today's wash is hidden under the open card; in Slide mode the hour gutter lies over the first column
  (`DESIGN.md` §12).
- app-shell: About links use the system link blue instead of the app's accent — fix in app-shell, then
  bump it here.
- The 0.2.0 leftovers (done-task patch, feed re-reads, full refetch, zone/locale restart, the ZenTask
  toggle race, URL-unsafe ids) were fixed in 0.3.0.

## Next phase — owner's requests (2026-11-30)

1. ~~Light / Dark / System appearance~~ — done in 0.2.0.
2. ~~Working hours highlight~~ — done in 0.2.0 (work days + hours, days off and off-hours shaded).
3. ~~"What's in this day" summary~~ — done in 0.3.0 (direction C "Day ribbon").
4. ~~ZenTask on the calendar~~ — done in 0.2.0 through a local feed file ZenTask writes (no network;
   spec `docs/superpowers/specs/2026-11-30-calslide-0.2.0-design.md`). Not advertised publicly.
5. ~~Custom highlighted days~~ — done in 0.3.0.

## Later

- **Android** (phase 2): same viewer on `CalendarContract`; needs its own spec first. Tags `android-vX.Y.Z`,
  not marked Latest.
