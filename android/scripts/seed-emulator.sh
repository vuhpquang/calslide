#!/usr/bin/env bash
# Fills an EMULATOR's calendar storage with made-up calendars and events (local accounts), through adb's own shell
# access: CalSlide itself can't write, on purpose. Never runs against a real phone.
#
#   android/scripts/seed-emulator.sh emulator-5556          # replaces earlier seeds
#   CLEAR=1 android/scripts/seed-emulator.sh emulator-5556  # only removes them
set -euo pipefail
S="${1:-}"
[[ "$S" == emulator-* ]] || { echo "seed: pass an emulator serial (emulator-XXXX)" >&2; exit 1; }
[[ "$(adb -s "$S" shell getprop ro.kernel.qemu | tr -d '\r')" == "1" || "$(adb -s "$S" shell getprop ro.boot.qemu | tr -d '\r')" == "1" ]] \
  || { echo "seed: $S is not an emulator" >&2; exit 1; }

TZ_NAME="$(adb -s "$S" shell getprop persist.sys.timezone | tr -d '\r')"
export TZ_NAME
# One script run in one adb shell: `content` starts a JVM per call, so round trips would double the time.
python3 - <<'PY' > "${TMPDIR:-/tmp}/calslide-seed.sh"
import os
from datetime import datetime, timedelta, date
from zoneinfo import ZoneInfo
tz = os.environ["TZ_NAME"] or "UTC"
Z = ZoneInfo(tz)
C = "content://com.android.calendar"
out = ["set -e"]
def q(v): return "'" + str(v).replace("'", "'\\''") + "'"
def sync(path, acc): return f"'{C}/{path}?caller_is_syncadapter=true&account_name={acc}&account_type=LOCAL'"
accounts = ["Work", "Personal"]
for a in accounts: out.append(f"content delete --uri {sync('calendars', a)} --where \"account_name='{a}' AND account_type='LOCAL'\"")
if os.environ.get("CLEAR") == "1":
    print("\n".join(out)); raise SystemExit
cals = [(101,"Work","Meetings",0x7C4DCC),(102,"Work","Focus",0x2F6FE4),(103,"Personal","Health",0xDB7A1C),
        (104,"Personal","Family",0x2F9D55),(105,"Personal","Holidays",0xD9484F),(106,"Personal","Football",0x7A6250)]
def signed(rgb): v = 0xFF000000 | rgb; return v - (1 << 32)
for i, acc, name, color in cals:
    binds = dict(_id=("l", i), account_name=("s", acc), account_type=("s", "LOCAL"), name=("s", name), calendar_displayName=("s", name),
                 calendar_color=("i", signed(color)), calendar_access_level=("i", 700), ownerAccount=("s", acc), visible=("i", 1),
                 sync_events=("i", 1), calendar_timezone=("s", tz))
    out.append(f"content insert --uri {sync('calendars', acc)} " + " ".join(f"--bind {k}:{t}:{q(v)}" for k, (t, v) in binds.items()))
today = datetime.now(Z).date()
mon = today - timedelta(days=today.weekday())
ms = lambda dt: int(dt.timestamp() * 1000)
# `content --bind` can't carry a colon in a value: keep them out of titles, places and notes.
def ev(cal, title, day, h, m, mins, rule=None, place=None, notes=None):
    s = datetime(day.year, day.month, day.day, h, m, tzinfo=Z)
    b = dict(calendar_id=("l", cal), title=("s", title), dtstart=("l", ms(s)), eventTimezone=("s", tz))
    if rule: b |= dict(rrule=("s", rule), duration=("s", f"PT{mins}M"))
    else: b["dtend"] = ("l", ms(s) + mins * 60000)
    if place: b["eventLocation"] = ("s", place)
    if notes: b["description"] = ("s", notes)
    out.append(f"content insert --uri '{C}/events' " + " ".join(f"--bind {k}:{t}:{q(v)}" for k, (t, v) in b.items()))
def allday(cal, title, day, days=1, rule=None):
    s = int(datetime(day.year, day.month, day.day, tzinfo=ZoneInfo("UTC")).timestamp() * 1000)
    b = dict(calendar_id=("l", cal), title=("s", title), dtstart=("l", s), eventTimezone=("s", "UTC"), allDay=("i", 1))
    if rule: b |= dict(rrule=("s", rule), duration=("s", f"P{days}D"))
    else: b["dtend"] = ("l", s + days * 86400000)
    out.append(f"content insert --uri '{C}/events' " + " ".join(f"--bind {k}:{t}:{q(v)}" for k, (t, v) in b.items()))
y0 = mon - timedelta(weeks=40)
d = lambda n: today + timedelta(days=n)
ev(101,"Standup",y0,9,30,15,"FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR","Online")
ev(101,"Design review",y0+timedelta(days=1),14,0,60,"FREQ=WEEKLY;BYDAY=TU,TH","Meeting room 4")
ev(101,"Sprint planning",y0,10,0,90,"FREQ=WEEKLY;INTERVAL=2;BYDAY=MO","Meeting room 1")
ev(101,"Demo and retro",y0+timedelta(days=4),16,0,60,"FREQ=WEEKLY;INTERVAL=2;BYDAY=FR","Town hall")
ev(102,"Focus time",y0,13,30,120,"FREQ=WEEKLY;BYDAY=MO,WE,FR")
ev(102,"Architecture sync",y0+timedelta(days=3),15,0,60,"FREQ=WEEKLY;BYDAY=TH")
ev(102,"Catch-up with Minh",y0+timedelta(days=2),11,0,30,"FREQ=WEEKLY;BYDAY=WE","Coffee corner")
ev(103,"Gym",y0,6,30,60,"FREQ=WEEKLY;BYDAY=MO,WE,FR","Riverside Gym")
ev(103,"Morning run",y0+timedelta(days=1),6,0,45,"FREQ=WEEKLY;BYDAY=TU,SA")
ev(104,"Family dinner",y0+timedelta(days=6),18,30,120,"FREQ=WEEKLY;BYDAY=SU","Grandparents' house")
ev(104,"Swimming lesson",y0+timedelta(days=5),9,0,60,"FREQ=WEEKLY;BYDAY=SA","City pool")
ev(106,"Football training",y0+timedelta(days=3),19,0,90,"FREQ=WEEKLY;BYDAY=TH","Football pitch 3")
# Today: busy, overlapping, long titles, one across midnight.
ev(102,"Release go/no-go",today,16,30,30)
ev(101,"Customer call, quarterly planning and next steps",today,14,30,60,None,"Online","Agenda<br>- Roadmap<br>- Pricing &amp; support")
ev(104,"Dinner with Trang",today,19,0,90,None,"The garden restaurant, table for two")
ev(104,"Night bus to the hills",d(3),22,30,420,None,"Bus station, gate 4")
ev(103,"Dentist",d(1),8,0,45,None,"Dental clinic, 2nd floor")
ev(102,"Vendor demo",d(1),10,30,60)
ev(102,"Hiring interview, Android engineer",d(1),11,0,60,None,"Meeting room 2")
ev(101,"Quarterly review",d(-1),9,0,180,None,"Town hall")
ev(101,"Budget check",d(-1),10,0,30)
ev(101,"Vendor lunch",d(-1),11,0,90)
for i, t in enumerate(["Breakfast briefing","Inbox","Support rota","Interview debrief","Lunch","Code review","Pairing on the sync engine","Metrics","Office hours","Write-up","Gym","Dinner","Reading"]):
    ev([101,102,103,104][i % 4], t, d(2), 7 + i, 0, 45, None, "Desk" if i % 3 == 0 else None)
allday(104,"Trip to the coast",d(3),4)
allday(104,"Mum's birthday",d(1),1,"FREQ=YEARLY")
allday(105,"New Year's Day",date(today.year+1,1,1),1)
allday(105,"Christmas Day",date(today.year,12,25),1,"FREQ=YEARLY")
allday(105,"Christmas Eve",date(today.year,12,24),1)
allday(102,"Sprint 26",mon,12)
allday(103,"Water plants",d(4),1)
allday(106,"Cup final weekend",d(4),2)
allday(105,"School closed",d(5),1)
allday(102,"Summer release",date(today.year,7,6),5)
allday(104,"Spring holiday",date(today.year,4,27),6)
print("\n".join(out))
PY
adb -s "$S" push "${TMPDIR:-/tmp}/calslide-seed.sh" /data/local/tmp/calslide-seed.sh >/dev/null
adb -s "$S" shell sh /data/local/tmp/calslide-seed.sh
echo "seed: done, $(adb -s "$S" shell content query --uri content://com.android.calendar/events --projection _id | grep -c Row) events in the provider"
