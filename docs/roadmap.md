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
- Time zone and locale are read once at launch; follow changes (`NSSystemTimeZoneDidChange`,
  `NSCurrentLocaleDidChange`) without a restart.
- Today's wash is hidden under the open card; in Slide mode the hour gutter lies over the first column
  (`DESIGN.md` §12).
- app-shell: About links use the system link blue instead of the app's accent — fix in app-shell, then
  bump it here.
- Left from the 0.2.0 final review (minor): a done task's pale fill looks
  like a bright patch on the off-hours wash in Light; ZenTask's share toggle flipped off→on quickly can
  leave no feed until the next edit; CalSlide re-reads the feed on every `widget.json` write in the same
  folder; each feed change refetches every loaded month; a non-URL-safe task id loses "Open in ZenTask";
  all-day feed items keep the old time zone until ZenTask rewrites the feed.

## Next phase — owner's requests (2026-11-30)

1. ~~Light / Dark / System appearance~~ — done in 0.2.0.
2. ~~Working hours highlight~~ — done in 0.2.0 (work days + hours, days off and off-hours shaded).
3. **"What's in this day" summary.** Clicking a day opens a modal that summarises the whole day: all-day
   items, timed events in order, free gaps, counts per calendar. Open question for the spec: how it
   coexists with Click mode (where a click already opens the day) — e.g. click the day header / date,
   double-click, or Space on the focused day.
4. ~~ZenTask on the calendar~~ — done in 0.2.0 through a local feed file ZenTask writes (no network;
   spec `docs/superpowers/specs/2026-11-30-calslide-0.2.0-design.md`). Not advertised publicly.
5. **Custom highlighted days.** Pick dates (one or a range) to highlight, with a colour and an optional
   label (trips, deadlines, holidays). Stored in CalSlide's own settings, not in a calendar. Shown on the
   canvas and in the year band.

## Later

- **Android** (phase 2): same viewer on `CalendarContract`; needs its own spec first. Tags `android-vX.Y.Z`,
  not marked Latest.
