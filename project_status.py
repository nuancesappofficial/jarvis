#!/usr/bin/env python3
"""Prints a status snapshot of each project in projects.json (cached 10 min) for Jarvis's chat context."""
import json, subprocess, time
from pathlib import Path

HOME = Path(__file__).resolve().parent
CACHE = HOME / "cache"; CACHE.mkdir(exist_ok=True)
TTL = 600

for p in json.loads((HOME / "projects.json").read_text()):
    f = CACHE / f"{p['id']}.txt"
    if f.exists() and time.time() - f.stat().st_mtime < TTL:
        out = f.read_text()
    else:
        try:
            out = subprocess.run(p["status"], shell=True, cwd=p["dir"], capture_output=True, text=True, timeout=25,
                                 env={"PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin", "HOME": str(Path.home())}).stdout
        except Exception as e:
            out = f"(status unavailable: {e})"
        out = out[:4000]
        f.write_text(out)
    print(f"=== {p['name']} [id: {p['id']}] — folder: {p['dir']}\n{out.strip()}\n")
