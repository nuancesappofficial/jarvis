#!/usr/bin/env python3
"""Run by Jarvis.app every minute. Announces meetings and to-do check-ups.
   --brief : speak a briefing right now (pet click)."""
import json, os, re, subprocess, sys
from datetime import datetime, timedelta
from pathlib import Path

HOME = Path(__file__).resolve().parent
STATE = HOME / "state.json"
BRIEFING_TIME = "09:00"              # morning briefing
CHECKUP_TIMES = ["13:00", "17:00"]   # to-do check-ups
WARN_MINUTES = 15                    # heads-up before each calendar event
WINDOW = 5                           # minutes of grace if the Mac was asleep

def speak(text, mood="info"):
    subprocess.run([str(HOME / "speak.sh"), text], env={**os.environ, "JARVIS_MOOD": mood})

def agenda():
    out = subprocess.run([str(HOME / "agenda")], capture_output=True, text=True, timeout=60)
    (HOME / "cache" / "agenda.json").write_text(out.stdout)
    return json.loads(out.stdout)

MAIL_TTL = 120  # seconds

def emails():
    """Unread inbox mail via the Mail app (needs Automation permission for Jarvis → Mail)."""
    cache = HOME / "cache" / "mail.json"
    if cache.exists() and datetime.now().timestamp() - cache.stat().st_mtime < MAIL_TTL:
        return json.loads(cache.read_text())
    res = {"ok": False, "total": 0, "items": []}
    try:
        subprocess.run(["open", "-gj", "-a", "Mail"], timeout=10)   # start Mail hidden if needed
        out = subprocess.run(["osascript", str(HOME / "mail_unread.applescript")],
                             capture_output=True, text=True, timeout=45)
        if out.returncode == 0:
            lines = out.stdout.strip().splitlines()
            res["ok"] = True
            head = lines[0].split("\t") if lines else []
            res["total"] = int(head[1]) if len(head) > 1 else 0
            res["accounts"] = int(head[2]) if len(head) > 2 else None
            res["inbox"] = int(head[3]) if len(head) > 3 else None
            for ln in lines[1:]:
                parts = ln.split("\t")
                if len(parts) >= 2:
                    sender = parts[0].split("<")[0].strip().strip('"') or parts[0]
                    res["items"].append({"from": sender, "subject": parts[1], "date": parts[2] if len(parts) > 2 else ""})
            res["items"].sort(key=lambda m: m["date"], reverse=True)
        else:
            res["error"] = out.stderr.strip()[:300]
    except Exception as e:
        res["error"] = str(e)
    cache.write_text(json.dumps(res, ensure_ascii=False))
    return res

def mail_line(m):
    if not m.get("ok"):
        return ""
    if not m["total"]:
        return "No new email."
    top = m["items"][0]
    return f"You have {plural(m['total'], 'unread email')}. The latest is from {top['from']}: {top['subject']}."

def parse(ts):
    return datetime.fromisoformat(ts.replace("Z", "+00:00")).astimezone().replace(tzinfo=None)

def clock(dt):
    return dt.strftime("%-I:%M %p").replace(":00 ", " ")

def plural(n, word):
    return f"{n} {word}{'' if n == 1 else 's'}"

def todo_line(rems, now):
    if not rems:
        return "Your to-do list is clear."
    overdue = [r for r in rems if "due" in r and parse(r["due"]) < now]
    names = ", ".join(r["title"] for r in rems[:3])
    line = f"You have {plural(len(rems), 'open task')}: {names}"
    line += f", and {len(rems) - 3} more." if len(rems) > 3 else "."
    if overdue:
        line += f" {len(overdue)} {'is' if len(overdue) == 1 else 'are'} overdue."
    return line

def schedule_line(events, rems, now, all_day=()):
    """Everything on today's plate: timed events + reminders with a time today (+ all-day events)."""
    end_today = now.replace(hour=23, minute=59)
    items = [(parse(e["start"]), parse(e["end"]), e["title"]) for e in events]
    items += [(parse(r["due"]), parse(r["due"]), r["title"]) for r in rems
              if "due" in r and now.date() == parse(r["due"]).date()]
    items.sort()
    upcoming = [i for i in items if i[1] >= now and i[0] <= end_today]
    earlier = [i for i in items if i[1] < now]
    parts = []
    if all_day:
        parts.append("All day: " + ", ".join(e["title"] for e in all_day) + ".")
    if upcoming:
        start, _, title = upcoming[0]
        when = "happening now" if start <= now else f"at {clock(start)}"
        parts.append(f"You have {plural(len(upcoming), 'item')} left on today's schedule. Next, {title}, {when}.")
        if len(upcoming) > 1:
            parts.append("After that: " + ", ".join(f"{t} at {clock(s)}" for s, _, t in upcoming[1:4]) + ".")
    elif earlier:
        parts.append(f"That's everything for today; you had {plural(len(earlier), 'item')} earlier.")
    elif not all_day:
        parts.append("Nothing is scheduled today.")
    return " ".join(parts)

def calendar_warning(data, state, today):
    """Remember calendars seen in the last 3 days; warn if some vanished (e.g. a Google account needs signing in)."""
    seen = state.get("calendars_seen", {})
    now_cals = set(data.get("calendars", []))
    for c in now_cals:
        seen[c] = today
    cutoff = (datetime.fromisoformat(today) - timedelta(days=3)).date().isoformat()
    seen = {c: d for c, d in seen.items() if d >= cutoff}
    state["calendars_seen"] = seen
    missing = [c for c in seen if c not in now_cals]
    if not missing:
        return ""
    return f"Note: I've lost sight of {plural(len(missing), 'calendar')} recently, so today's schedule may be incomplete."

def greeting(now):
    return "Good morning, sir." if now.hour < 12 else "Good afternoon, sir." if now.hour < 18 else "Good evening, sir."

def due(hm, now):
    h, m = map(int, hm.split(":"))
    t = now.replace(hour=h, minute=m)
    return t <= now < t + timedelta(minutes=WINDOW)

def watch_hits(said_mail):
    """Announce unread mail matching watch.json rules (once per message)."""
    wf = HOME / "watch.json"
    if not wf.exists():
        return []
    rules = json.loads(wf.read_text())
    m = emails()
    out = []
    for item in m.get("items", []):
        key = f"{item['from']}|{item['subject']}|{item['date']}"
        if key in said_mail:
            continue
        for r in rules:
            f_ok = not r.get("from") or any(k.lower() in item["from"].lower() for k in r["from"])
            s_ok = not r.get("subject") or any(k.lower() in item["subject"].lower() for k in r["subject"])
            if f_ok and s_ok:
                said_mail.add(key)
                out.append((f"Sir, it's arrived: {r['label']}. An email from {item['from']}, titled {item['subject']}.", "alert"))
                break
    return out


CJK = re.compile(r"[\u2e80-\u9fff\uff00-\uffef]+")
PREFIX = re.compile(r"^\s*(class|lesson|event)?\s*in\s+\d+\s*min(ute)?s?\s*[:：-]\s*", re.I)
LABEL = re.compile(r"^\s*(reminder|todo|to-do|提醒)\s*[:：-]\s*", re.I)

def short_title(title):
    """'Class in 15 min: SPH3U' → 'SPH3U'; 'Yvonne 數學' → 'Yvonne' (the English voice can't read Chinese)."""
    t = LABEL.sub("", PREFIX.sub("", title or ""))
    t = CJK.sub(" ", t)
    t = re.sub(r"\s+", " ", t).strip(" -–—:|·,()[]")
    return t or "an event"

def is_event_prompt(rem, events):
    """True for reminders that only duplicate a calendar event (e.g. 'Class in 15 min: SPH3U')."""
    if PREFIX.match(rem.get("title", "")):
        return True
    rt = short_title(rem.get("title", "")).lower()
    return any(short_title(e["title"]).lower() == rt for e in events)

def today_schedule(gevents, now):
    """Upcoming Google calendar events today: 'SPH3U at 4:30 PM, Yvonne at 6:00 PM'."""
    end_today = now.replace(hour=23, minute=59)
    up = sorted((parse(e["start"]), short_title(e["title"])) for e in gevents
                if parse(e["end"]) > now and parse(e["start"]) <= end_today)
    if not up:
        return "Nothing left on your calendar today."
    return "Today: " + ", ".join(f"{t} at {clock(s)}" for s, t in up) + "."

def other_reminders(rems, gevents, now):
    """Timed reminders still ahead today that aren't just prompts for calendar events. No overdue items."""
    items = sorted((parse(r["due"]), short_title(r["title"])) for r in rems
                   if "due" in r and parse(r["due"]) >= now and parse(r["due"]).date() == now.date()
                   and not is_event_prompt(r, gevents))
    if not items:
        return ""
    return " ".join(f"Reminder at {clock(s)}: {t}." for s, t in items)

def main():
    if "--mail" in sys.argv:
        print(json.dumps(emails(), ensure_ascii=False)); return
    now = datetime.now().replace(second=0, microsecond=0)
    today = now.date().isoformat()
    state = json.loads(STATE.read_text()) if STATE.exists() else {}
    said = {k for k in state.get("said", []) if k.startswith(today)}
    data = agenda()
    events = [e for e in data.get("events", []) if not e.get("allDay")]
    all_day = [e for e in data.get("events", []) if e.get("allDay")]
    rems = data.get("reminders", [])
    cfg = json.loads((HOME / "calendars.json").read_text()) if (HOME / "calendars.json").exists() else {}
    sched = set(cfg.get("schedule", []))   # calendars that count as "today's schedule"
    gevents = [e for e in events if (e.get("calendar") in sched if sched else e.get("google"))]
    cal_note = calendar_warning(data, state, today)
    msgs = []

    if not data.get("calendarAccess") or not data.get("remindersAccess"):
        if "--brief" in sys.argv:
            msgs.append(("I can't see your calendar or reminders yet, sir. Please grant access in System Settings, Privacy and Security.", "alert"))
    elif "--brief" in sys.argv:
        msgs.append((" ".join(x for x in [greeting(now), today_schedule(gevents, now), other_reminders(rems, gevents, now), cal_note] if x), "info"))
    else:
        if due(BRIEFING_TIME, now) and f"{today}|brief" not in said:
            said.add(f"{today}|brief")
            msgs.append((" ".join(x for x in [greeting(now), today_schedule(gevents, now), other_reminders(rems, gevents, now), cal_note] if x), "info"))
        for hm in CHECKUP_TIMES:
            if due(hm, now) and f"{today}|check|{hm}" not in said:
                said.add(f"{today}|check|{hm}")
                rest = [x for x in [today_schedule(gevents, now), other_reminders(rems, gevents, now)]
                        if x and not x.startswith("Nothing left")]
                if rest:   # stay quiet when there's nothing ahead
                    msgs.append(("Quick check-in, sir. " + " ".join(rest), "info"))
        for e in gevents:   # one heads-up per Google calendar event, 15 minutes before
            mins = (parse(e["start"]) - now).total_seconds() / 60
            key = f"{today}|{e['id']}|{e['start']}|warn"
            if 0 < mins <= WARN_MINUTES and key not in said:
                said.add(key)
                msgs.append((f"Sir, {short_title(e['title'])} at {clock(parse(e['start']))}, in {plural(round(mins), 'minute')}.", "info"))

    # reminders coming due right now
    for r in rems:
        if "due" in r:
            mins = (parse(r["due"]) - now).total_seconds() / 60
            key = f"{today}|rem|{r['title']}|{r['due']}"
            if -2 <= mins <= 0 and key not in said and not is_event_prompt(r, gevents):
                said.add(key)
                msgs.append((f"Sir, a reminder: {short_title(r['title'])}.", "alert"))
    # watched mail (keys kept across days)
    said_mail = set(state.get("mail_seen", []))
    msgs += watch_hits(said_mail)

    STATE.write_text(json.dumps({"calendars_seen": state.get("calendars_seen", {}), "mail_seen": sorted(said_mail)[-500:], "said": sorted(said), "access": {"calendar": data.get("calendarAccess"), "reminders": data.get("remindersAccess")}, "checked": now.isoformat()}))
    for text, mood in msgs:
        speak(text, mood)

if __name__ == "__main__":
    main()
