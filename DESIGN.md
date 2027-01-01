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
| Days-off tint (and off-hours tint) | `Theme.weekend`, pre-composited over the canvas into one opaque colour | black 5 % | white 3 % |
| Event fill | `Theme.eventFill(color)`; the canvas composites it over the canvas into one opaque colour (`EventPaint`), so an event keeps its hue on today's background and the weekend wash | calendar colour at 18 % | calendar colour at 34 % |
| Event stripe | calendar colour, solid, 3 pt | | |
| Text | `NSColor.labelColor`, `.secondaryLabelColor`, `.tertiaryLabelColor` | system | system |
| Canvas secondary / tertiary text | `Theme.readableText(_:on:)`: the system colour made just opaque enough for 4.5:1 on the canvas, weekend wash, today's background and card; tertiary never stronger than secondary; a Tiles day outside the month draws its text opaque in `outsideText`, readable over any calendar's faded fill (`Theme.outsideSurfaces`); `Theme.secondaryText` is the same for SwiftUI text on the canvas (the access states) | ≈ black 55 % | ≈ white 55 % |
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

| Size `Theme.Size` | overview 46 · header 50 · toolbar 52 · allDayRow 17 (max 3 rows) · allDayBar 15 · stackedRow 20 · stackedRowTitle 18 · stackedTick 5 · agendaRow 34 · openDay 250 · eventStripe 3 · overlapDot 3 · nowLine 2 · nowDot 4 · contentInset 6 · cardInset 2 × 4 · hoverCard 260 · detailPopover 320 · calendarSwatch 8 · statePanel 380 (access-state column) · todayBorder 1.5 · hourHandle 28 × 6 (grab slop `Theme.hourHandleSlop` 4 × 8) · hourGutter 44 (the hours' own column in the Timeline) · accentSwatch 18 (dot 6) |
|---|---|

Canvas layout groups (all in `Theme.swift`; positions are on the 2/4/8 scale where the type allows):

| Group | What it holds |
|---|---|
| `Theme.Header` | header tiers by column width (full ≥ 24 · short weekday ≥ 44 · weekday + month ≥ 176 · compact ≥ 15 · else sparse labels 32 apart), text insets (8, tight 2), baselines and badge positions inside the 50 pt header, today bar |
| `Theme.Row` | event rows: column inset 3, row gap 2 / tick gap 1, text inset 4 after the stripe, time→title gap 8, end inset 4 (12 with an overlap dot), dot inset 6, min widths (dot 16, text 32, hit 6), agenda top 4, all-day top 2 / text inset 6; a truncated text keeps ≥ 3 characters before its ellipsis or isn't drawn (`truncatedMinCharacters`) |
| `Theme.Slots` | time-slot blocks: lane gap 2, tick inset 1, min block 16 / tick 2, Timeline ticks ≥ 8 × 8 pt tinted with a stripe (`tintedTickMinWidth/Height`), title from 14 pt tall, second line from 28, hour guides every 6 h (3 h for ranges ≤ 12 h) dashed 2/4, hour labels 12 tall, 4 (`labelInset`) from the gutter's trailing edge; the open tile's handle hours with 4 padding on an 85 % backdrop of the card's fill |
| `Theme.Density` | year zoom: one bar per day, 96 pt at 8 busy hours, min 2 |
| `Theme.Overview` | the band: busy scale (8 h), bar alpha 35–75 %, insets, bar gap/min width, all-day mark, month ticks/labels, now tick |
| `Theme.Tiles` | Tiles view: weekday strip 24 (baseline 16), open row/column scale 1.7, tile date line 26 (baseline 18, inset 6), today badge 22 × 22 at 3, all-day rows kept per week 2 (the open tile's week: 3), other months' content at 45 %, the open tile's hour rail 6 + label gap 6 |

Detail thresholds (`DetailLevel`, core): full ≥ 120 pt, title ≥ 56, tick ≥ 6, otherwise density.

## 4. Typography

The canvas draws with text styles (`NSFont.preferredFont(forTextStyle:)`), never fixed sizes:

- **Weekday:** `.caption1`, tertiary (the canvas's readable tertiary, ≥ 4.5:1).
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
    canvas (or the weekend wash, or the open day's card) into one opaque colour, under the events. None at
    year zoom.
  - **Date badge:** the accent badge above. With all three off, today is only its date in the accent.
- **Days off and off hours:** a day that isn't one of the work days gets the whole column washed in the
  days-off tint (when "Shade days off" is on). With Time slots on and "Shade hours outside working time" on,
  a work day's hours outside working time get the same opaque tint: Timeline from the header's edge to the
  first visible hour and from the last visible hour to the bottom, Tiles over the tile's hour area (the open
  tile's agenda card takes none). On today's column it is today's background over the tint. No wash at year
  zoom, and none in stacked mode (no hours there), where only days off show.
- **All-day row:** bars spanning their days in the tinted calendar colour, at most 3 rows. A title that can't
  keep 3 characters before its ellipsis isn't drawn ("C…" says nothing; the bar alone does).
- **Density bar (year zoom):** one bar per day in the accent at 35–75 % by busy hours (as in the band),
  hanging from the top of the event area, 96 pt at 8 h. With time slots on, the busy spans sit at their
  hours instead. No calendar colours at this width: they would only be confetti.
- **Stacked event row:**
  - tinted fill, radius `event`, and a 3 pt stripe in the calendar colour
  - full: time + title
  - title: title only
  - narrower: coloured ticks
  - "+N more" when the column is full; a day squeezed down to ticks shows as many ticks as fit instead of a
    lone "+N more", so a busy day never looks empty
- **Timed event block (time slots on):** the same style, placed by hour, with lanes for overlaps. In the
  Timeline a block too narrow for text (a month's ≈ 38 pt columns) keeps the tint and stripe without text, so a
  month reads as calm tints, not a barcode; under 8 pt wide or tall it is a solid tick at 60 % / 75 %.
- **Hour gutter (Timeline, time slots on):** a plain canvas column, `hourGutter` 44 pt, before the first day,
  with a separator at its trailing edge. The days share the rest of the width and are clipped to it; no
  event draws, hovers or opens under it, and pointing at it closes the open day. Its hours are `.caption2`,
  trailing, each centred on its guide; with a 12-hour clock they drop the minutes ("10 AM") to fit. Without
  time slots, and in Tiles, there is no gutter and the days take the whole width.
- **Hour handles (time slots on):** two accent capsules (`hourHandle` 28 × 6, fully rounded) at the first
  and last hour of the range, each with its hour (`.caption2` semibold in `accentText`). In the Timeline's
  gutter they are trailing like the hours, the first one's hour under it and the last one's over it; an hour
  label they would touch isn't drawn. In Tiles they are `Space.xs` in from the open tile's leading edge with
  the hour beside them on the hour-label backdrop. Shown only while the pointer is in the gutter (Tiles: the
  open tile's first 44 pt) or a handle is being
  dragged — no fade. Over a handle the cursor is `resizeUpDown` and the tooltip says "Drag to change the
  first hour" / "…last hour". Dragging moves that end in whole hours (0…24, at least 4 h; y maps through
  the range the drag started with) and redraws live; double-click resets to 0–24. The same values as
  Settings → General → Time slots (whose From/To options also keep 4 h; a stored shorter range grows to 4 h
  on load); the keyboard way is View → Hour Range.
- **Overlap dot:** 3 pt radius `Theme.now` at the top-right of an event that overlaps another.
- **Open-day agenda card:** the open column is drawn as a card (control background, separator stroke,
  radius `card`). It keeps what the day's column shows: today's background, or a highlighted day's tint,
  composited over the card's own colour (`TimelinePalette.cardFill`). Its stacked rows grow to `agendaRow` and show the location on a second line.
- **Tiles (month grid):** one month as weeks × 7 under a strip of weekday names, separator lines between
  tiles, the weekend wash, and per tile: the date (`.title3` semibold; today on the accent badge; the
  month's short name beside the 1st; days of other months tertiary with their fills and stripes at 45 % and
  their text opaque in the readable `outsideText`), the week's
  all-day bars spanning their days, then the day's events as stacked rows (detail by tile width, "+N more"
  on its own line; a tile squeezed by the slide falls back to coloured ticks, so a busy day never looks
  empty). Time slots on: events by hour inside the tile as coloured ticks (an hour is too short
  for a title), and the open tile becomes a time-anchored agenda: a thin hour rail with each event's time
  + title beside its block, pushed down so labels never overlap. Each label is an event row (tint + stripe in
  the calendar colour), so it pairs with its block on the rail by colour even when pushed below it. The open tile (Slide: hovered, its row
  and column grow with the same spring; Click: clicked) is the agenda card.
- **Hover card (Click mode):** a native popover-style panel listing the day's events.
- **Event details:** an `NSPopover` with title, when, calendar, location, meeting link, notes, attendees,
  a close button and "Open in Calendar".
- **Toolbar:** native toolbar with the month title (the window's navigation title: "December 2026",
  "2026" at year zoom, "Nov – Dec 2026" / "Dec 2026 – Jan 2027" when a span shorter than a month crosses
  one; `SpanTitle`), ‹ Today ›, the View and Interaction segmented controls, a Time slots button toggle and
  zoom − + (disabled in Tiles and at 7 / 366 days). Every item has a tooltip naming its key. Hidden while
  an access state shows.
- **Calendar sidebar:** stock `NavigationSplitView` sidebar (hidden by default, ⌘⌥S; shown or hidden and its
  width are remembered, the width by AppKit's own split view autosave) of stock
  checkboxes grouped by account (sorted by account, then calendar), each labelled with an 8 pt swatch in
  the calendar colour and the title; one borderless "Hide all" / "Show all" per account in its header.
  Settings → Calendars is the same `CalendarList` in a grouped form, with a "ZenTask" section above it
  (one stock toggle, "Show ZenTask tasks", footer "Dated tasks from ZenTask on this Mac. Each list is a
  calendar below.") that exists only while ZenTask's feed file does; the lists form a "ZenTask" group.
- **ZenTask tasks** draw as events in their list's colour (neutral grey without one). A done task is dimmed:
  its fill, tick and stripe at `Theme.doneEmphasis` (45 %) of an event's strength; the fill stays translucent
  (unlike other events' opaque ones) so it blends with the days-off wash or highlight tint under it, and its
  title is `doneText` (secondary text made ≥ 4.5:1 on the darkest and lightest possible dimmed fill over every
  surface, so on any list colour; `DoneTaskPaintTests`) with a 1 pt strike through the x-height (all-day bars, stacked rows,
  slot labels, tile rows); the hover card strikes it and the details popover adds a "Status: Done" row. Its
  popover says "List" instead of "Calendar" and offers "Open in ZenTask" instead of "Open in Calendar".
- **Access states:** replace the year band and the canvas: a left-aligned column (`statePanel` wide)
  centred in the canvas, a `.title` SF Symbol (`calendar`, `calendar.badge.exclamationmark` when
  denied), a `.title3` semibold line, an explanation in `Theme.secondaryText` (≥ 4.5:1) and one prominent
  button.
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
  (no opacity). Today: Border, Background, Date badge toggles. Then Working time: Work days (seven stock
  `.button` toggles with the weekday's short name (Mon), in the first-day-of-week order, full name as tooltip and
  accessibility label), From / To (30-minute steps in the chosen time format), Shade days off, Shade hours
  outside working time; footer "Days that aren't work days are days off. Shading hours needs Time slots on."
  Then Show year overview. The first row is Appearance: a segmented System / Light / Dark that sets the
  appearance of every window at once. Stock grouped form, nothing restyled.

### Highlighted days (0.3.0)

The user's own marks on days. Nine preset colours (`Theme.highlightColor`, ≥ 3:1 on the canvas in both
appearances). A highlighted day gets an opaque tint of its colour (10 % light / 16 % dark, composited over
the day's own surface: canvas, days-off wash, today's background, the open day's card); the most recently made highlight wins the
tint, every label shows. The label is a pill in the all-day area above the events' rows (a leading stripe in
the colour tells it from an event; multi-day ones span their days). The year band gets a wash behind the
bars with a 2 pt solid cap. A drag across day headers (Timeline) or tile date lines (Tiles) selects days with
an accent wash and outline while the editor popover is open. The editor is stock controls: label field,
nine swatches, From / To date fields, Cancel (leading) / Save.

### Day summary sheet (0.3.0, direction C "Day ribbon")

A 640 × 540 pt sheet: header (‹ ›, the date, highlight pills, close), four stats (busy, free in working time or
"Day off", events, tasks), then a 0–24 h ribbon (working hours on the `card` band, the rest on
`Theme.ribbonOff`, items as blocks in their calendar colour at `ribbonBlockAlpha`, labelled every 3 h) beside
a stock inset `List`: All day, Schedule (with "Free a – b" rows), Tasks (all-day and done ones), By calendar.
Hovering a block or a row lights the other; a row or block opens the details popover. Stock controls only.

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
#   canvas (1180 × 668, the window's content): timeline-month-stacked, timeline-month-slots,
#   timeline-slide-open, timeline-click-card, timeline-week, timeline-year, tiles, tiles-slide, tiles-slots,
#   highlights-{timeline,slots,tiles,open} (open = a highlighted day slid open), highlight-selecting{,-tiles},
#   today-styles (border + background + badge, two weeks), today-no-badge, accent-orange (slide open),
#   hour-handles (time slots 8–20, handles shown), hour-handles-12h, hour-handles-tiles, appearance-{dark,light}-forced-{canvas,detail-popover} (the pref applied through
#   `followAppearance()`, no appearance of its own on the render; the log prints the effective appearance), working-time-slots (06–22, work days Mon–Thu, so Friday is a day off), working-time-tiles;
#   at their fitting size: detail-popover, hover-card, about (checked to be 420 pt wide: never collapsed);
#   chrome: window-toolbar (1180 × 52), window-sidebar, access-request, access-denied, no-calendars,
#   settings-{general,appearance,calendars,updates,about} (720 × 500), settings-appearance-full (720 × 900),
#   settings-appearance-{dark,light}-forced;
#   zentask-tasks, zentask-tasks-slots (week, made-up fixture feed), zentask-detail-popover (a done task),
#   zentask-hover-card, zentask-settings-calendars (720 × 700);
#   plus menus.txt (the View menu, submenus included, in three states)
CALSLIDE_FIXTURES=1 swift run CalSlide    # debug run on fixture calendars (never the real ones)
```

Snapshot runs use `FixtureSource` and a throwaway defaults domain. They never touch
`/Applications/CalSlide.app`. Everything is drawn **offscreen** with `cacheDisplay` (it works with the screen
locked and needs no Screen Recording grant), in a window that reports itself key so controls draw active.
What can't draw into a cached bitmap is laid out from the same views instead (`UI/SnapshotViews.swift`):

- the native toolbar (Liquid Glass) → `window-toolbar`: the toolbar's own item views in their order, without
  the glass;
- the split view's glass sidebar → `window-sidebar`: `CalendarSidebar` beside the year band and canvas;
- the Settings sidebar's selection (a black capsule when cached) → the shell's `sidebarRow` style marks the
  selected page with the system's unemphasized selection colour (snapshot only);
- the About icon of a bare `.build` binary → `Sources/CalSlide/Resources/AppIcon.png` from the checkout.

## 12. Known gaps

- Full `design-check` loop (Task 10, 2026-11-29): every state above, light + dark, three rounds; fixed:
  calm tinted ticks in the month time-slot view, ticks instead of a lone "+N more" in squeezed tiles, the
  Tiles agenda labels paired with their rail blocks, no "C…" titles, canvas secondary/tertiary text raised to
  4.5:1, fixture trips matching their flights; fix round 1: readable out-of-month titles in Tiles, opaque
  event fills so today's column keeps the calendar hues.
- Offscreen renders differ from the live window in a few native details: segmented controls and switches
  draw their "on" state grey (the app isn't active), the toolbar shows its items without the glass, the
  Settings sidebar's selection is a stand-in. The real look is checked in the preview install.
- The About links and buttons take CalSlide's own teal, not the accent picked in Settings. A bare `.build`
  binary shows "Version 0.0.0 (0)"; the built `.app` shows the real version.
- In Tiles, the open tile's handle hours sit on an 85 % backdrop over its events: legible, but their
  contrast depends on the block behind them.
- In the compact header tier, the month's name under the 1st's date runs into the next column (a deliberate
  marker, as before).
- Tiles with time slots on is a time map: with the default 0–24 h range an hour is ~4 pt in a tile, so
  only the open tile shows titles. A narrower hour range in Settings gives more room.
- `timeline-click-card` shows the opened day only: an `NSPopover` can't render offscreen, so the hover
  card's content is rendered on its own as `hover-card`.
- At month zoom (≈38 pt columns) the stacked days show coloured ticks, as in the prototype; titles appear
  as a day slides open.
- The handles' hover, drag, double-click, cursor and tooltip, the live re-tint of the toolbar, the custom
  colour panel and the system accent following System Settings can only be tried in the running app
  (preview install).
- The System accent swatch shows the system accent's current colour, so with the default blue it looks
  like the Blue preset; the divider before it and its tooltip tell them apart.
- UI copy uses US spelling ("Accent color", "Custom color"), as macOS does; DESIGN.md prose keeps British.

## 13. Android

The same product and palette, laid out for a finger. Code: `android/app/src/main/kotlin/com/vuhpquang/calslide/`
(`ui/theme/Theme.kt` = `Palette`, `timeline/TimelineRenderer.kt` = `Metrics`).

**Accent:** Settings → General → Accent color offers the Mac's choices: the six presets of §3 (teal by default), the
system's accent (Android's wallpaper colour, `system_accent1_600` light / `_200` dark) and a custom colour. The row is
eight 28 dp circles in 48 dp targets, a ring round the one in use, a wallpaper and a palette glyph on the last two; the
custom colour opens a dialog with Hue, Saturation and Brightness and today's date as it will look in light and in dark.
Presets are used as they are. The other two are moved in lightness until they read (`core/Contrast`): `accent` (fills and
strokes on the canvas) ≥ 3:1 on the canvas and the open day, `accentText` (Material's `primary`: buttons, links, values)
≥ 4.5:1 up to a dialog's surface, text on either ≥ 4.5:1. Today's background follows the accent, and the secondary and
tertiary text on it is raised to 4.5:1 where a very light or very dark accent needs it (`PaletteTest`).

| By window width, never by device (`core/WindowLayout`) | Compact (< 600 dp, or < 480 dp high) | Medium (600 to 839) | Expanded (≥ 840) |
|---|---|---|---|
| Default zoom (compact and wide each remember their own) | 2 weeks | month | month |
| Slide falloff σ | 0.55 | 0.9 (the Mac's) | 0.9 |
| Open day | up to 56 % of the width | 27 % of the width, 250 to 300 dp | the same |
| Toolbar | title ▾ · today, View, calendars, settings | ‹ Today › title ▾ · Days Hours Month (icons), calendars, settings | calendars, ‹ Today › title ▾ · Days Hours Month (icon and name), − +, settings |
| Month | even weeks, the open day in a frame under its week | tiles, the Mac's | tiles |
| Day summary | sheet | sheet | column, 360 dp, on the right; the calendars fold away while it shows |
| Calendars | sheet | sheet | sidebar, 256 dp; shown from 1000 dp until the user chooses |
| Event details, highlight editor | sheet | popover | popover |

| `Metrics` (dp) | header 56 · hours' column ≥ 40 · all-day row 24 (bar 21, max 3 rows) · row 24 · agenda row 52 · tick 5 · stripe 3 · card inset 1.5, radius 14 · event radius 6 · smallest block 17 |
|---|---|

- **Title:** without room it shortens before it is cut: "Dec 2026" in the month grid, "Dec – Jan 2027" at New Year.
- **Type:** Roboto through the theme, canvas text in sp (11 to 13, dates 20). Everything that holds text grows with the
  font size; checked at 1.5.
- **Touch:** only a slide moves through the days: it goes on from the open day, by how far the finger moves and never by
  where it is (one screen width = the days in view), and past the last day the range comes along. A short touch opens
  exactly the day it landed on; on the open day it opens an event's details, or closes the day from its empty space. A
  finger that rests changes nothing. The dates (or two fingers) pan; pinch zooms; up and down scrolls the open day. A
  light tick marks each new day. The day stays open when the finger lifts.
- **Today** (Settings → Today: Border, Background, Date badge; each on by default and combinable, as on the Mac, §5): the
  border (accent, 1.75 dp) runs around today's column or tile whether it is open or not, and fades out under 15 dp of
  width; the open card keeps today's background. Without the badge the date is `Palette.todayText`, the accent read at
  4.5:1 on every ground a day can have. The narrow header's tick, the year band's mark and the open day's frame in the
  phone's month don't depend on the switches. The widget follows them.
- **Hours' column (time slots):** its own column, events never run under it. The now label drops AM/PM.
- **View** (canvas https://claude.ai/artifact/JHXBoRWbttNE9x8VwehcUG, picked 2026-12-30, as is everything down to the widget):
  Days, Hours, Month. On a phone one button wears the icon of the view in use and opens a menu of icon + name, the
  current one on `accentSoft` with a check. The open day goes along from view to view; in Month the title's menu lists the year's months.
- **Month grid, phone** (B "Tuần mở"): seven even columns that never move. The open day's cell is the tab of a
  full-width frame under its week (accent border 1.5, radius 14, at most 56 % of the height): one line of highlights and
  all-day events, then 44 dp rows that scroll. A closed cell: date 13 sp, bars 4 dp (highlights first, at most 4 rows),
  ticks. Days of the months around are faded into their ground and open in place.
- **Month grid, tablet:** the Mac's tiles (§5) on the same data; the open tile says "+N more", it doesn't scroll. Tiles at
  least 100 dp high write their first all-day event out.
- **Touch in the grid:** a slide goes on from the open day (`core/GridSlide`): one column = a day, 84 dp up or down = a
  week; inside the frame up and down scrolls and sideways still changes the day. Two fingers, or a swipe on the weekday
  names, turn the month, once per swipe. A wheel's notch is a month. A pen or mouse opens tiles as it hovers; on the
  phone's grid it clicks, because the frame would push the weeks around under it.
- **Day summary** (A "Dải ngang"): the ribbon button on the open day (it replaces the Mac's double-click), or Space.
  Numbers, a 24-hour ribbon that writes out what fits (`core/DayRibbon`), all-day events, the events with the free gaps
  between them. It follows whatever opens another day: a slide, a tap, the keys, its own ‹ ›; a hover doesn't.
- **Highlighted days** (A): tint 0.10 light, 0.16 dark, less where the quiet text would drop under 4.5:1; the label as a
  pill above the all-day events, over the days it lasts, and a line in the year band. "Highlight day" is in the summary; a
  touch on a label edits it. The editor holds label, nine colours, from and to, and the days show the change as it is
  made. Delete is undone from a snackbar. Settings → General → Highlighted days lists them all.
- **Widget** (C "Dải mở", `widget/`): 24 dp corners, 10 dp around. By size: five days with the title and ‹ Today ›; the
  five days alone, today's list starting at what isn't over; under 270 dp wide, today and its next events. Closed days are
  40 dp (up to 64 on a wide one), the open one takes the rest. When a day is too long, what is over makes room first.
- **Pen, mouse, trackpad** (0.2.0): what they point at opens, as on the Mac; it closes 0.15 s after they leave, or on
  the hours. A click or a pen's tap opens an event's details, and the slide holds still while those show. The wheel
  zooms around the pointer (over an open day that overflows it scrolls that day); sideways, Shift+wheel and two
  fingers on a trackpad pan; a trackpad pinch zooms. Dragging over the days follows like hovering, dragging the dates pans.
- **Palm:** while a pen is in range, and for 0.4 s after, touches on the timeline and the year band do nothing
  (`core/PalmGuard`).
- **Keyboard:** the Mac's keys (`core/Shortcut`; Android lists them under Meta+/): ← → a page, Shift+← → the day before or
  after, Shift+↑ ↓ a week, T, + −, Esc, Space the day's summary, Ctrl+1 2 3 the views, Ctrl+, , Ctrl+Alt+S calendars,
  Ctrl+Alt+H highlight, Ctrl+Shift+T time slots, Alt(+Shift)+↑ ↓ hour range.
- **Popover:** 360 dp, beside the event's day and level with the event; under it, else over it, where neither side has room.
- **Resizing** keeps the open day and the dates; a split screen that shrinks and grows back shows the same days again.
- **Sheets** for an event and the calendar list; **pages** for Settings and About. Stock Material 3 controls, not restyled.
- **Accessibility:** the timeline reads as one element that speaks the open day, with actions for next and previous
  day, zoom and close. With animations off in Android's settings every spring jumps to its end.
- **Privacy footnote** under "Share anonymous usage data" is the one written-out explanation (consent).

**Render recipe:** an emulator with `android/scripts/seed-emulator.sh <serial>`, `adb shell cmd uimode night yes|no`,
`adb shell cmd device_state state 0|2` (folded, unfolded), `adb exec-out screencap -p`. Look at: 2 weeks, month, year;
stacked and time slots; a slide halfway (`input motionevent`); a busy day; the sheets; Settings; font size 1.5. Tablet: AVD at 2304 × 1440,
`wm density` 240, 288, 320, 360 (1536, 1280, 1152, 1024 dp), portrait (`settings put system user_rotation 1`), split half
and third (`dumpsys activity service SystemUIService WMShell splitscreen moveToSideStage <task> 1`). Pen, mouse, trackpad
and keyboard: `PointerTest`, or virtual devices through `/system/bin/uinput` when pen and palm have to overlap.

Month: phone and tablet, a day open in the first and the last week, a month of six weeks. Summary, editor, Highlighted days.
The widget on the emulator's launcher at 4 × 4, 4 × 2 and 2 × 2.

**Known gaps:** at month zoom on a phone a closed day is ticks only. The widget's picture is redrawn, not animated, and
follows a new font size only the next time it is drawn.
