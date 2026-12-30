# CalSlide for Android: design

Date 2026-12-29. Phase 2 of CalSlide (`docs/roadmap.md`). Same product as the Mac app, designed for a finger.
Approved scope: the owner's run of 2026-12-29 (no canvas round; choices are listed under "Choices to veto").

## Goal

Open the phone, see two weeks at once, drag a finger across them and read each day as it slides open. Read-only.

## What 0.1.0 does

| Area | Behaviour |
|---|---|
| Source | `CalendarContract` (every calendar Android syncs). `READ_CALENDAR` only. |
| Timeline | Year band, day headers, all-day bars, one column per day. The open day is an agenda card. |
| Slide | One finger, sideways, anywhere on the days. Moves on from the open day by the distance slid; the day stays open when the finger lifts. (Changed 2026-12-30, see below.) |
| Tap | A short touch on a day opens exactly that day. An event in the open day shows its details. The open card's empty space closes it. A longer touch does nothing. |
| Scroll | Up / down on the open card scrolls a long agenda. |
| Pan | Drag the day headers (with a fling), two fingers on the days, or keep sliding at the screen edge. |
| Zoom | Pinch, or the title's menu (1 week, 2 weeks, month, 3 months, year). 7 to 366 days. |
| Jump | Today button; tap or drag the year band. |
| Time slots | Toggle: events at their hour with lanes for overlaps, hour gutter, now line, off-hours shading. |
| Calendars | Show / hide per calendar, grouped by account, Hide all / Show all. |
| Details | Title, when, calendar, place, link, people, notes, Open in Calendar. |
| Settings | General, Working time, Updates, About, in that order. |
| Updates | GitHub releases `android-v*`; idle when App Depot is installed. |
| Remembered | Span, open day, time slots, hidden calendars, every setting. If the open day was today, the next launch opens the new today. |

Not in 0.1.0: month tiles, day summary, highlighted days, widgets, accent choice, tablets' side panel.
Since then: accent choice (2026-12-30, `DESIGN.md` §13).

## Architecture (`android/`, package `com.vuhpquang.calslide`, minSdk 34, Compose)

- `core/`: pure Kotlin port of `CalSlideCore` with its tests: `DayIndexer`, `TimeSpan`, `SlideWeighting`,
  `EventLayout`, `DetailLevel`, `SpanTitle`, `HourRange`, `WorkingTime`; plus touch-only `SlideTouch` and `Spring`.
  Times are epoch milliseconds, days are `LocalDate` counts from 2001-01-01.
- `data/`: `CalendarProvider` (the only file that may touch the provider), `CalendarStore` (month cache,
  hidden calendars, busy hours), `Prefs`.
- `timeline/`: `TimelineModel` (gestures → span, open day, spring), `TimelineRenderer` (one Canvas pass),
  `TimelineCanvas` (input), `YearBand`.
- `ui/`: screens and sheets. `update/`: `AppUpdater`.

### Rules that are easy to get wrong

- **All-day events** are stored in UTC. `AllDay.localRange` turns their UTC dates into local midnights, so a
  birthday never lands on the day before.
- **Recurring events** come from `Instances`, one row per occurrence; the id is `eventId:begin`.
- **Read-only** is enforced by `ReadOnlyTest`: no `WRITE_CALENDAR` in any manifest, no insert / update /
  delete / batch call in any source set, provider access in one file.
- **Zone changes** rebuild the indexer and refetch; saved days are calendar dates, not indices.
- **A slide counts distance, not position** (owner, 2026-12-30): a slide starts from the open day and every dp is worth
  the same part of a day. Until 0.2.0 it started from the day *drawn* under the finger and blended into the absolute
  finger-to-day mapping over 96 dp, so touching already changed the day, and over the wide open card the speed depended
  on where the finger was. Picking the day under a finger is now only the tap's job; the tap reads the day at
  touch-down and forgives a small roll of the fingertip (`SlideTouch.leavesTap`).

### Slide weighting on a narrow screen

The Mac's falloff (σ 0.9) shares the open width with two wide neighbours; on 412 dp that caps the open day at
about 164 dp. Below 600 dp of width σ is 0.55 and the open day takes up to 56 % of the width. From 600 dp the Mac's
values apply.

## Look

Direction C "Horizon" (`DESIGN.md`): the year band, teal, calendar colours as tint plus stripe, the open day as the
only card. Touch sizes: agenda rows 52 dp, 48 dp targets. Light, dark and system.

## Choices to veto

1. The open day stays open after the finger lifts (the Mac closes it when the pointer leaves).
2. Two weeks by default on a phone, a month on a wide screen.
3. A light haptic tick as each day opens.
4. Launch returns to where you left off, following today when today was open.

## Release

Tag `android-vX.Y.Z`, asset `CalSlide-X.Y.Z-android.apk`, never marked Latest (the Mac updater reads Latest).
Catalog slug `calslide-android`, tag pattern `^android-v`; the Mac entry's `^v` can't match it.
