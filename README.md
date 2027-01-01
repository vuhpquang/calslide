# CalSlide

Slide through your whole calendar at a glance. CalSlide shows a week, a month or a whole year as one
row of day columns. Move the pointer over a day and it slides open into a small agenda while its
neighbours make room. A year overview along the top shows how busy every day is; click it to jump.

It reads every calendar your Mac already syncs — iCloud, Google, Exchange/Outlook, CalDAV and
subscribed calendars — and never changes them.

![CalSlide's month timeline with one day slid open](docs/images/timeline-light.png)

![The Tiles view in Dark Mode, the hovered day grown into an agenda](docs/images/tiles-dark.png)

## What it does

- **Slide or Click.** Days glide open under the pointer, or stay still until you click one.
- **Zoom from a week to a year** with the trackpad, the scroll wheel or `+` / `−`; swipe sideways (or
  `←` / `→`) to move through time, `T` for today.
- **Timeline or Tiles.** A strip of days, or a classic month grid.
- **Time slots on or off.** Events at their exact hour, or stacked as a list. Drag the top or bottom of
  the hour range to show only the hours you care about.
- **Today stands out** with a border, a wash and a date badge — each one optional.
- **Your colors.** Pick an accent color; events keep their calendar colors. Follow the system, or keep
  CalSlide Light or Dark.
- **Working time.** Pick your work days and hours; days off and the hours outside work are shaded.
- **What's in this day.** Double-click a day (or press Space) for a summary: how busy it is, the free
  time in your working hours, every event in order and a ribbon of the whole day.
- **Highlight your own days.** Right-click a day, or drag across the dates, to mark a trip, a deadline or a
  holiday with a label and a color.
- **Choose which calendars show** from the sidebar (`⌥⌘S`) or Settings.

![Settings → Appearance](docs/images/settings-appearance.png)

## Install

Download `CalSlide.dmg` from the [latest release](https://github.com/vuhpquang/calslide/releases/latest)
and drag CalSlide to Applications, or install it from App Depot. CalSlide is not notarized: the first
time, open it from System Settings → Privacy & Security → Open Anyway. It asks once for access to your
calendars and updates itself from this repository's releases.

macOS 26 or later.

## On Android

The same strip of days, made for a finger: slide to go through the days one by one, or tap the one you want, and it
stays open to read. Drag the dates to move through time, pinch from a week to a year, tap an event for its
details. Switch between days, hours and a month grid whose days open where they are; open a day's summary to see what is
on and what is free; highlight your own days with a label and a color. A home screen widget keeps five days in reach and
opens the one you touch. Phones, foldables and tablets, light and dark. It shows every calendar Android syncs and can only read them:
the app never asks for permission to change a calendar.

![CalSlide on an Android phone, light and dark](docs/images/android.png)

On a tablet the calendars stay beside the timeline and an event's details open next to it. Hover an S Pen, a
mouse or a trackpad over a day and it slides open, as on the Mac; a palm resting on the screen is ignored. The Mac's
keyboard shortcuts work too, and split screen keeps your place.

![CalSlide on an Android tablet](docs/images/android-tablet.png)

Get it from App Depot, or download `CalSlide-X.Y.Z-android.apk` from the newest `android-v…` entry on the
[releases page](https://github.com/vuhpquang/calslide/releases). It updates itself from there, or through App
Depot when that is installed. Android 14 or later.

## Privacy

CalSlide only reads your calendars, on your Mac, phone or tablet. It never creates, edits or deletes an event, and
your calendar data never leaves the device. It makes two kinds of network request: the update check against this
repository's GitHub releases, and anonymous usage data sent to `pulse.vuhpquang.com` — app launches and
updates, which features are opened (for example "day summary" or "zoom"), the app and system version, device
model, screen size, language and time zone, with a random install ID. Never calendar names, event titles,
dates or anything else from your calendars, and never your IP address (the server derives a city-level
location from it and discards it). Turn it off in Settings → Updates → "Share anonymous usage data".
The screenshots above use made-up calendars.

## Building

```bash
cd macos
swift build && swift test
CALSLIDE_FIXTURES=1 swift run CalSlide     # run on made-up calendars
./build.sh                                  # signed CalSlide.app + CalSlide.dmg in macos/build/
```

---

Made by Ha Phung Quang Vu · [vuhpquang.com](https://vuhpquang.com) ·
[GitHub](https://github.com/vuhpquang) · [LinkedIn](https://www.linkedin.com/in/vuhpquang/)

© 2026–2027 Ha Phung Quang Vu · MIT License
