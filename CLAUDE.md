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
```

## Layout

- `macos/Sources/CalSlideCore` — pure: day indexing, zoom/pan, column/event/tile layout (Foundation only).
- `macos/Sources/CalSlide` — the app: `App/` (scenes, app-shell glue, defaults), data sources, views.

GitNexus can't parse Swift; don't run `npx gitnexus analyze` in this repo.
In the hub, bump the pointer with `git add projects/calslide` and commit `chore: bump calslide submodule`.
