# CalSlide — notes for Claude

CalSlide is a **read-only** calendar viewer: a timeline of day columns where the day under the pointer
slides open (modelled on Timeslide's interaction, with its own look). macOS first (`macos/`, Swift
Package, macOS 26+), Android later (`android/`, phase 2). Repo `vuhpquang/calslide` (public), branch
`main` (also the release branch — push straight to it). Bundle id `com.vuhpquang.calslide`.

- Spec: `docs/superpowers/specs/2026-11-29-calslide-design.md`. Plan: `docs/superpowers/plans/2026-11-29-calslide-macos.md`.
- Calendars come from EventKit only (everything macOS syncs: iCloud, Google, Exchange, CalDAV, ICS).
  **Never write to the event store** — `ReadOnlyTests` greps `Sources/` for `save(`/`remove(`/`commit(`.
- No network except app-shell's updater. Snapshots, README and portfolio images use fixture data only.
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
silicon, after the Task 10 polish): **timeline stacked p50 2.0 ms / p95 2.3 ms; time slots p50 2.9 ms / p95
3.1 ms; tiles stacked p50 3.0 ms / p95 3.4 ms; tiles time slots p50 2.4 ms / p95 2.6 ms**; the frame build is ~0.02 ms (everything
per-day is cached per store revision). Tiles stacked costs most: ~35 tiles of text whose truncation
changes as the slide resizes them (truncated lines are cached per 2 pt width bucket).
What it cost before: translucent fills over full-height columns (the weekend wash) dominated at 6–7 ms
p95; the palette now pre-composites it into an opaque colour. Event fills are opaque too (composited over the
canvas), which took tiles stacked from 5.7 to 3.4 ms p95. Keep large fills opaque. The palette is
resolved once per appearance and each calendar's fill/tick colours once per store revision.

## Layout

- `macos/Sources/CalSlideCore` — pure: day indexing, zoom/pan, column/event/tile layout (Foundation only).
- `macos/Sources/CalSlide` — the app: `App/` (scenes, app-shell glue, defaults), data sources, views.

GitNexus can't parse Swift; don't run `npx gitnexus analyze` in this repo.
In the hub, bump the pointer with `git add projects/calslide` and commit `chore: bump calslide submodule`.
