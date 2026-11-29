---
name: CalSlide
platform: macos
appearance: light+dark
tokens: macos/Sources/CalSlide/DesignSystem/Theme.swift
design_doc: docs/superpowers/specs/2026-11-29-calslide-design.md
dials:
  variance: 5              # stock window, toolbar and Settings; the timeline itself is a custom canvas
  motion: 6                # the slide is the product: days glide open; everything else is still
  density: 6               # a month of days with their events at once, an agenda only in the open day
fonts: system
accent: "#0F7C74 / #3CC4B4"   # default; the owner may pick another (AccentChoice)
---

# CalSlide design

## 1. The look

CalSlide is a standard macOS window whose content is one wide **strip of day columns**. Above it sits
the **year overview** (direction C "Horizon", picked by the owner on 2026-11-29 from three interactive
directions): a 46 pt band with one bar per day of the year. Bar height shows how busy the day is,
months are labelled, days with an all-day event are marked, and an accent outline shows the visible span. Click or drag
the band to jump.

Below it the days show their events **stacked as lists by default** (time slots off). Move the
pointer over a day and it glides open while its neighbours make room. The open day becomes a small
**agenda card** with time, title and place. With time slots on, events sit at their hour instead.

The colour comes from the user's calendars. CalSlide's own colour is **teal** (`#0F7C74` light,
`#3CC4B4` dark) by default, used only for today, the visible span outline, the hour handles and the selected
toggles. The owner can pick another accent in Settings → Appearance (a preset, a custom colour or the
system accent); everything that uses the accent follows it at once.

Load-bearing ideas:

1. **The slide is the hero.** Nothing else moves. Chrome stays native and quiet, so the motion of
   the columns is what you notice.
2. **Always know where you are in the year.** The overview band is always visible and shows the span
   you are looking at.
3. **Calendars are the colour.** Events use their calendar's colour as a tint with a solid stripe.
   The accent never competes with them.
4. **Detail follows width.** A column shows what fits: a full row, a title, a coloured tick, or a
   density bar at year zoom.

## 2. Identity and references

The interaction is modelled on **Timeslide** (timeslide.io): its three toggles (View, Interaction,
Time slots), the Slide and Click modes, zoom from a week to a year, and Reduce Motion selecting Click.
Never copied from it: its name, icon, colours, layout or copy. The year overview band, the
stacked-by-default days and the agenda card are CalSlide's own. Apple Calendar is the native
reference for event popovers and calendar colours, which come from the system.

## 3. Tokens

All in `macos/Sources/CalSlide/DesignSystem/Theme.swift`.

| Role | Token | Light | Dark |
|---|---|---|---|
| Accent (today, span outline, hour handles, selection) | `Theme.accent` (teal default) | `#0F7C74` | `#3CC4B4` |
| Text on accent | `Theme.onAccent` | `#FFFFFF` | `#06201D` |
| Accent wash | `Theme.accentSoft` | `#DCEFEC` | `#173A36` |
| Accent as small text (hour-handle labels, today's date without its badge) | `Theme.accentText`: the accent moved in lightness to ≥ 4.5:1 on the canvas (teal and the presets: unchanged) | | |
| Today's background | accent at `Theme.todayWashAlpha` over the canvas (pre-composited, opaque) | 7 % | 14 % |
| Now line, overlap dot | `Theme.now` | `#E5484D` | `#FF6B6F` |
| Weekend column tint | `Theme.weekend` | black 2.5 % | white 3 % |
| Event fill | `Theme.eventFill(color)` | calendar colour at 18 % | calendar colour at 34 % |
| Event stripe | calendar colour, solid, 3 pt | | |
| Text | `NSColor.labelColor`, `.secondaryLabelColor`, `.tertiaryLabelColor` | system | system |
| Lines | `NSColor.separatorColor` | system | system |
| Open-day card | `NSColor.controlBackgroundColor` + separator stroke | system | system |

The accent tokens resolve the current `AccentChoice`. The presets, the custom-colour rules and the
contrast maths live in `macos/Sources/CalSlide/DesignSystem/AccentChoice.swift` (stored as `calslide.accent`);
`Theme.swift` only exposes the resolved tokens. Presets, light / dark (text on accent is white in light, a near-black of the hue in dark):

| Preset | Light | Dark |
|---|---|---|
| teal (default) | `#0F7C74` | `#3CC4B4` |
| blue | `#1D63C4` | `#5AA2FF` |
| indigo | `#4B45C2` | `#9590FF` |
| orange | `#B04A0A` | `#FF9A4D` |
| pink | `#B82C66` | `#FF7AAE` |
| graphite | `#5B636D` | `#A7AFB9` |

Every preset has ≥ 3:1 on its canvas (white / `#1E1E1E`) and ≥ 4.5:1 for the date on its badge
(`AccentChoiceTests`). A **custom** colour is used as picked in light (darkened in lightness only if it is
under 3:1 on white) and raised in lightness for dark until it reaches 3:1 on `#1E1E1E`; text on it is
white or near-black, whichever reads better; its wash (`accentSoft`) is the accent at
`Theme.accentSoftAlpha` (14 % / 20 %) over the canvas. **System** uses `controlAccentColor` and follows
System Settings. Canvas palettes are cached per (appearance, accent).

| Spacing `Theme.Space` | xxs 2 · xs 4 · s 8 · m 12 · l 16 · xl 24 |
|---|---|

| Radius `Theme.Radius` | event 5 · allDay 4 · card 10 · todayBadge 7 · spanOutline 4 · compactBadge 5 · swatch 2.5 · slotTick 2 · hourLabel 3 |
|---|---|

| Size `Theme.Size` | overview 46 · header 50 · toolbar 52 · allDayRow 17 (max 3 rows) · allDayBar 15 · stackedRow 20 · stackedRowTitle 18 · stackedTick 5 · agendaRow 34 · openDay 250 · eventStripe 3 · overlapDot 3 · nowLine 2 · nowDot 4 · contentInset 6 · cardInset 2 × 4 · hoverCard 260 · detailPopover 320 · calendarSwatch 8 · statePanel 380 (access-state column) · todayBorder 1.5 · hourHandle 28 × 6 (grab slop `Theme.hourHandleSlop` 4 × 8) · hourGutter 44 · accentSwatch 18 (dot 6) |
|---|---|

Canvas layout groups (all in `Theme.swift`; positions are on the 2/4/8 scale where the type allows):

| Group | What it holds |
|---|---|
| `Theme.Header` | header tiers by column width (full ≥ 24 · short weekday ≥ 44 · weekday + month ≥ 176 · compact ≥ 15 · else sparse labels 32 apart), text insets (8, tight 2), baselines and badge positions inside the 50 pt header, today bar |
| `Theme.Row` | event rows: column inset 3, row gap 2 / tick gap 1, text inset 4 after the stripe, time→title gap 8, end inset 4 (12 with an overlap dot), dot inset 6, min widths (dot 16, text 32, hit 6), agenda top 4, all-day top 2 / text inset 6 |
| `Theme.Slots` | time-slot blocks: lane gap 2, tick inset 1, min block 16 / tick 2, title from 14 pt tall, second line from 28, hour guides every 6 h (3 h for ranges ≤ 12 h) dashed 2/4, hour labels 12 tall with 4 padding on an 85 % canvas backdrop |
| `Theme.Density` | year zoom: one bar per day, 96 pt at 8 busy hours, min 2 |
| `Theme.Overview` | the band: busy scale (8 h), bar alpha 35–75 %, insets, bar gap/min width, all-day mark, month ticks/labels, now tick |
| `Theme.Tiles` | Tiles view: weekday strip 24 (baseline 16), open row/column scale 1.7, tile date line 26 (baseline 18, inset 6), today badge 22 × 22 at 3, all-day rows kept per week 2 (the open tile's week: 3), other months' content at 45 %, the open tile's hour rail 6 + label gap 6 |

Detail thresholds (`DetailLevel`, core): full ≥ 120 pt, title ≥ 56, tick ≥ 6, otherwise density.

## 4. Typography

The canvas draws with text styles (`NSFont.preferredFont(forTextStyle:)`), never fixed sizes:

- **Weekday:** `.caption1`, tertiary.
- **Date number:** `.title3` semibold; on today it is on-accent over a todayBadge.
- **Event title:** `.caption1` semibold.
- **Times:** `.caption1` with monospaced digits, secondary.
- **Month labels** in the band: `.caption2` semibold, secondary.
- **Toolbar title** ("December 2026"): `.headline`.

## 5. Components

- **Year overview band:**
  - one bar per day, accent at 35–75 % opacity by busy hours (8 h = full)
  - all-day mark: a 2 pt line under the day in the colour of its first all-day event
  - month ticks and labels, and today's tick in the accent
  - span outline: accent 1.5 pt, rounded 4
  - click or drag centres the span there
- **Day header:**
  - weekday, plus the month when wide
  - date number
  - today = the number on an accent badge (with the badge off: the number in the accent, `.title3` semibold;
    the compact tier's caption date likewise; both in `accentText`, ≥ 4.5:1)
- **Today's highlight** (Settings → Appearance → Today, each part on by default and combinable):
  - **Border:** a `todayBorder` 1.5 pt accent stroke on the card's outline of today's column (inset
    `cardInset`, radius `card`) — in Tiles, of today's tile. Above the weekend wash, below events; when today
    is the open day it takes the place of the card's separator stroke. Columns narrower than
    `Header.compactMin` (15 pt) get no border (their header marks today).
  - **Background:** today's column/tile in the accent at `todayWashAlpha` (7 % / 14 %), composited over the
    canvas (or the weekend wash) into one opaque colour, under the card and the events. None at year zoom.
  - **Date badge:** the accent badge above. With all three off, today is only its date in the accent.
- **All-day row:** bars spanning their days in the tinted calendar colour, at most 3 rows.
- **Density bar (year zoom):** one bar per day in the accent at 35–75 % by busy hours (as in the band),
  hanging from the top of the event area, 96 pt at 8 h. With time slots on, the busy spans sit at their
  hours instead. No calendar colours at this width: they would only be confetti.
- **Stacked event row:**
  - tinted fill, radius `event`, and a 3 pt stripe in the calendar colour
  - full: time + title
  - title: title only
  - narrower: coloured ticks
  - "+N more" when the column is full
- **Timed event block (time slots on):** the same style, placed by hour, with lanes for overlaps.
- **Hour handles (time slots on):** two accent capsules (`hourHandle` 28 × 6, fully rounded) at the first
  and last hour of the range, `Space.xs` in from the leading edge of the hour gutter (the canvas's first
  `hourGutter` 44 pt; in Tiles the open tile's), each with its hour beside it on the hour-label backdrop
  (`.caption2` semibold in `accentText`). Shown only while the pointer is in the gutter or a handle is being
  dragged — no fade. Over a handle the cursor is `resizeUpDown` and the tooltip says "Drag to change the
  first hour" / "…last hour". Dragging moves that end in whole hours (0…24, at least 4 h; y maps through
  the range the drag started with) and redraws live; double-click resets to 0–24. The same values as
  Settings → General → Time slots (whose From/To options also keep 4 h; a stored shorter range grows to 4 h
  on load); the keyboard way is View → Hour Range.
- **Overlap dot:** 3 pt radius `Theme.now` at the top-right of an event that overlaps another.
- **Open-day agenda card:** the open column is drawn as a card (control background, separator stroke,
  radius `card`). Its stacked rows grow to `agendaRow` and show the location on a second line.
- **Tiles (month grid):** one month as weeks × 7 under a strip of weekday names, separator lines between
  tiles, the weekend wash, and per tile: the date (`.title3` semibold; today on the accent badge; the
  month's short name beside the 1st; days of other months tertiary with their content at 45 %), the week's
  all-day bars spanning their days, then the day's events as stacked rows (detail by tile width, "+N more"
  on its own line; a tile squeezed by the slide falls back to coloured ticks, so a busy day never looks
  empty). Time slots on: events by hour inside the tile as coloured ticks (an hour is too short
  for a title), and the open tile becomes a time-anchored agenda: a thin hour rail with each event's time
  + title beside its block, pushed down so labels never overlap. The open tile (Slide: hovered, its row
  and column grow with the same spring; Click: clicked) is the agenda card.
- **Hover card (Click mode):** a native popover-style panel listing the day's events.
- **Event details:** an `NSPopover` with title, when, calendar, location, meeting link, notes, attendees,
  a close button and "Open in Calendar".
- **Toolbar:** native toolbar with the month title (the window's navigation title: "December 2026",
  "2026" at year zoom, "Nov – Dec 2026" / "Dec 2026 – Jan 2027" when a span shorter than a month crosses
  one; `SpanTitle`), ‹ Today ›, the View and Interaction segmented controls, a Time slots button toggle and
  zoom − + (disabled in Tiles and at 7 / 366 days). Every item has a tooltip naming its key. Hidden while
  an access state shows.
- **Calendar sidebar:** stock `NavigationSplitView` sidebar (hidden by default, ⌘⌥S, remembered) of stock
  checkboxes grouped by account (sorted by account, then calendar), each labelled with an 8 pt swatch in
  the calendar colour and the title; one borderless "Hide all" / "Show all" per account in its header.
  Settings → Calendars is the same `CalendarList` in a grouped form.
- **Access states:** replace the year band and the canvas: a left-aligned column (`statePanel` wide)
  centred in the canvas, a `.title` SF Symbol (`calendar`, `calendar.badge.exclamationmark` when
  denied), a `.title3` semibold line, a secondary explanation and one prominent button.
- **View menu:** Timeline ⌘1, Tiles ⌘2 (checkmarked), Switch to Click/Slide ⌘⇧I, Time Slots ⌘⇧T
  (checkmarked), Hour Range ▸ (Earlier Start ⌥↑, Later Start ⌥↓, Earlier End ⌥⇧↑, Later End ⌥⇧↓, Reset to
  Whole Day; each disabled at its limit and while time slots are off; a move that lengthens the range is
  always allowed), Zoom In ⌘+ (⌘= works too, without a second item: a key monitor
  on the main window), Zoom Out ⌘−, Today ⌘T, Calendar Sidebar ⌘⌥S (checkmarked; a fixed title,
  because macOS 26 keeps a hidden ⌥⌘S "Toggle Sidebar" and a renamed SwiftUI item loses the shortcut).
- **app-shell:** About window, Settings shell (General, Appearance, Calendars, Updates, About), updater,
  What's New. The About and Settings links take the accent.
- **Settings → General:** Interaction (segmented), then On launch, show (This month / Where I left off),
  First day of week (System (…) / Monday / Sunday / Saturday — feeds the Tiles grid, week starts and week
  numbers), Time format (System / 12-hour / 24-hour — every time label: events, hour guides, handles,
  popovers, the From/To pickers), Show week numbers; then Time slots From / To.
- **Settings → Appearance:** Accent color — a row of round preset swatches (18 pt, separator ring, the
  chosen one carries a 6 pt dot in the text-on-accent colour; plain buttons with the name as tooltip and
  accessibility label), a divider, the System accent swatch; then a stock `ColorPicker` "Custom color"
  (no opacity). Today: Border, Background, Date badge toggles. Then Shade weekends and Show year overview.
  Stock grouped form, nothing restyled.

## 6. Layout and density

- **Window:** default 1180 × 720, minimum 720 × 480.
- **Vertical order:** toolbar, overview band (46; hidden when Settings → Appearance turns it off), day
  header (50), all-day rows (0–3 × 17), events.
- **Columns:** fill the width (`ColumnLayout`). The open day targets 250 pt and the falloff is
  σ = 0.9 days in Slide. Click opens only the clicked day.
- **Defaults:** a month is visible (or, by default, wherever the window was at quit: Settings → General →
  On launch). Zoom runs 7…366 days.
- **Sidebar:** hidden by default (⌘⌥S), standard width.
- **Density 6:** the month view shows every event as at least a tick. The agenda card is the only
  place with two-line rows.

## 7. Depth, materials, glass

The toolbar and sidebar use the system's own materials (Liquid Glass on macOS 26). The only custom
depth is the open-day card's separator stroke. There are no shadows on events, and no glass inside
the canvas.

## 8. Motion

- **The slide:** a critically damped approach of the focus position and open progress,
  `Theme.Motion.slideResponse` = 0.2 s to settle, driven by the view's display link and stopped when
  settled.
- **Other timings:** the hover card appears after `Theme.Motion.hoverDelay` = 0.12 s. Zoom and pan
  follow the input directly, with no animation.
- **Reduce Motion:** the slide jumps straight to its end state. Click is the first-launch default.
- Nothing else animates.

## 9. States

- **No access yet:** "See all your calendars in one strip", what CalSlide reads (and that it never
  changes anything), "Allow access".
- **Denied:** "CalSlide can't see your calendars", where to turn it on, "Open Privacy Settings".
  Settings → Calendars says "CalSlide can't see your calendars. Turn on calendar access in System Settings →
  Privacy & Security → Calendars." (before access is asked: "… Allow access in the main window.")
- **No calendars:** "No calendars yet", plus how to add accounts in System Settings → Internet
  Accounts, "Open Internet Accounts".
- **Empty day:** an empty column. The hover card says "No events".
- **Loading a month:** the columns draw at once and events appear when the fetch lands, with no
  spinner (fetches are fast and local).
- **Long titles:** truncated with an ellipsis to the column width. Full text is in the popover.
- **Many events:** "+N more" in stacked mode. Lanes narrow in time-slot mode.

## 10. Do's and don'ts

- Do keep every colour on a token or a system colour. Calendar colours come from EventKit.
- Do draw the header and the columns from the same `[Column]` in one pass, so they can never drift.
- Don't animate anything except the slide.
- Don't put the accent on events.
- Don't show real calendar data in snapshots.

**Allowed exceptions:** none.

## 11. Render recipe

From `macos/`:

```bash
swift build
CALSLIDE_SNAPSHOT=/tmp/calslide-shots .build/debug/CalSlide
# → /tmp/calslide-shots/<state>-{light,dark}.png:
#   timeline-month-stacked, timeline-month-slots, timeline-slide-open, timeline-click-card,
#   timeline-week, timeline-year, tiles, tiles-slide, tiles-slots, today-styles (border + background +
#   badge, two weeks), today-no-badge, accent-orange (slide open), hour-handles (time slots 8–20, handles
#   shown), hour-handles-tiles, detail-popover, hover-card,
#   window, window-sidebar, access-request, access-denied, no-calendars,
#   settings-{general,appearance,calendars,updates,about}; plus menus.txt (the View menu, submenus included,
#   in three states)
CALSLIDE_FIXTURES=1 swift run CalSlide    # debug run on fixture calendars (never the real ones)
```

Snapshot runs use `FixtureSource` and a throwaway defaults domain. They never touch
`/Applications/CalSlide.app`. Whole windows (`window*`, access states, `settings-*`) are real windows parked
one pixel on screen below everything and captured with `screencapture -l`, so they need Screen Recording
for the terminal; they render as inactive windows (greyed toolbar, untinted controls).

## 12. Known gaps

- Timeline renders (month stacked/slots, slide open, click open day, week, year, details, hover card)
  were checked light + dark when the canvas was built (2026-11-29), tiles (plain, slide open, time slots
  with today open) when Tiles was built (2026-11-29); the window chrome, sidebar, access states and Settings
  when they were built (2026-11-29). The full `design-check` loop runs in Task 10.
- Window renders show an inactive window: the selected segments' accent and the prominent buttons'
  colour are only visible in the real app. A bare `.build/debug` binary has no bundle, so the About pane
  shows a generic icon and "Version 0.0.0 (0)"; the built `.app` shows the real ones.
- The sidebar's width is SwiftUI's standard and isn't saved separately (spec goal 11 asks for it).
- Tiles with time slots on is a time map: with the default 0–24 h range an hour is ~4 pt in a tile, so
  only the open tile shows titles. A narrower hour range in Settings gives more room.
- `timeline-click-card` shows the opened day only: an `NSPopover` can't render offscreen, so the hover
  card's content is rendered on its own as `hover-card`.
- At month zoom (≈38 pt columns) the stacked days show coloured ticks, as in the prototype; titles appear
  as a day slides open.
- Task 9b renders (today styles, no badge, orange accent, hour handles in Timeline and Tiles, Settings →
  Appearance and General) were checked light + dark on 2026-11-29. The handles' hover, drag, double-click,
  cursor and tooltip, the live re-tint of the toolbar, the custom colour panel and the system accent
  following System Settings can only be tried in the running app (preview install).
- The System accent swatch shows the system accent's current colour, so with the default blue it looks
  like the Blue preset; the divider before it and its tooltip tell them apart.
- In Slide mode the Timeline's hour gutter lies over the first visible column: moving to the handles opens
  that day, and the open card sits under the handles and their labels while they show. Harmless (the drag
  holds the slide), but the handles never get a column of their own.
- UI copy uses US spelling ("Accent color", "Custom color"), as macOS does; DESIGN.md prose keeps British.
