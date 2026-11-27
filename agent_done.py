#!/usr/bin/env python3
"""Called (in the background) by agent-hook.sh. Announces a Claude session only when it has really stopped,
using the session's title. Usage: agent_done.py <hook-json-file>"""
import json, os, re, subprocess, sys, time
from pathlib import Path

HOME = Path(__file__).resolve().parent
SETTLE = int(os.environ.get("JARVIS_SETTLE", 20))  # seconds the session must stay quiet before we call it done

def records(path, start=0):
    out = []
    try:
        with open(path, "rb") as f:
            f.seek(start)
            for line in f:
                try: out.append(json.loads(line))
                except Exception: pass
    except FileNotFoundError:
        pass
    return out

def title_of(path, cwd):
    title = ""
    for r in records(path):
        if r.get("type") == "custom-title" and r.get("customTitle"):
            title = r["customTitle"]
        elif r.get("type") == "agent-name" and r.get("agentName") and not title:
            title = r["agentName"]
    if title and not re.search(r"[　-鿿]", title):
        return title
    folder = os.path.basename(cwd or "")
    if folder and not re.search(r"[　-鿿]", folder):
        return folder
    return "one of your sessions"

def resumed(new):
    """True if the session did more work after the Stop (background task, side session, etc.)."""
    for r in new:
        if r.get("type") == "assistant":
            return True
        if r.get("type") == "user" and not r.get("isMeta"):
            return True
    return False

def main():
    d = json.loads(Path(sys.argv[1]).read_text()); os.unlink(sys.argv[1])
    event, tp, cwd = d.get("hook_event_name", "Stop"), d.get("transcript_path", ""), d.get("cwd", "")
    if event == "Notification":
        msg = d.get("message", "")
        if "waiting for your input" in msg.lower():   # idle ping after a Stop we already announced
            return
        text, mood = f"Sir, Claude needs your attention in {title_of(tp, cwd)}.", "alert"
    else:
        if d.get("stop_hook_active"):
            return
        time.sleep(2)
        size = os.path.getsize(tp) if tp and os.path.exists(tp) else 0
        time.sleep(SETTLE)
        if tp and resumed(records(tp, size)):
            return
        text, mood = f"Sir, Claude has finished in {title_of(tp, cwd)}.", "done"
    subprocess.run([str(HOME / "speak.sh"), text], env={**os.environ, "JARVIS_MOOD": mood})

if __name__ == "__main__":
    main()
