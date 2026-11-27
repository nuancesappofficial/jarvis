#!/usr/bin/env python3
"""Checklist tool for Jarvis: edits a dashboard's status.json safely
(path = the "checklist" field of a project in projects.json).
  checklist.py list                      numbered tasks per school (+ shared)
  checklist.py done  <school|shared> <n>  tick task #n
  checklist.py undo  <school|shared> <n>  untick task #n
  checklist.py add   <school|shared> "<text>"
"""
import json, os, sys, tempfile
from datetime import date

from pathlib import Path
_projects = json.loads((Path(__file__).resolve().parent / "projects.json").read_text())
STATUS = next(p["checklist"] for p in _projects if p.get("checklist"))

def load():
    with open(STATUS, encoding="utf-8") as f:
        return json.load(f)

def save(d):
    d["updated"] = date.today().isoformat()
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(STATUS), suffix=".json")
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(d, f, ensure_ascii=False, indent=2)
    os.replace(tmp, STATUS)

def tasks_of(d, key):
    if key == "shared":
        return "Shared", d.setdefault("shared", [])
    for s in d["schools"]:
        if s["id"] == key or s["name"].lower().startswith(key.lower()):
            return s["name"], s.setdefault("tasks", [])
    sys.exit(f"No school '{key}'. Ids: " + ", ".join(s["id"] for s in d["schools"]) + ", shared")

def main(a):
    d = load()
    if not a or a[0] == "list":
        for s in d["schools"]:
            print(f"[{s['id']}] {s['name']} — {s['state']} — deadline {s.get('deadline')}")
            for i, t in enumerate(s.get("tasks", []), 1):
                print(f"   {i}. {'✓' if t['done'] else '□'} {t['text']}")
        print("[shared]")
        for i, t in enumerate(d.get("shared", []), 1):
            print(f"   {i}. {'✓' if t['done'] else '□'} {t['text']}")
        return
    cmd, key = a[0], a[1]
    name, tasks = tasks_of(d, key)
    if cmd in ("done", "undo"):
        n = int(a[2])
        if not 1 <= n <= len(tasks):
            sys.exit(f"{name} has {len(tasks)} tasks")
        tasks[n - 1]["done"] = cmd == "done"
        save(d)
        print(f"{'Ticked' if cmd == 'done' else 'Unticked'} {name} #{n}: {tasks[n-1]['text']}")
    elif cmd == "add":
        tasks.append({"text": a[2], "done": False})
        save(d)
        print(f"Added to {name}: {a[2]}")
    else:
        sys.exit(__doc__)

if __name__ == "__main__":
    main(sys.argv[1:])
