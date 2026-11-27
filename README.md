# Jarvis — a desk companion for macOS

A floating, Iron-Man-style HUD that **talks to you through your earphones** (it never listens) and
pushes your music into the background while it speaks.

- **Briefings** — today's schedule from a chosen calendar, plus reminders, spoken at 09:00 / 13:00 / 17:00
- **Heads-ups** — 15 minutes before each event, and when a timed reminder comes due
- **Agent notifications** — when a Claude Code session or Antigravity task really finishes (by session title)
- **Mail** — unread summary and full-mailbox search (Mail.app), plus "tell me when X arrives" watches
- **Console** — click the reactor: chat with Jarvis (Claude), a Goals | Reminders to-do list, project launchers
- **Natural voice** — local [Kokoro](https://github.com/thewh1teagle/kokoro-onnx) TTS (British voices), falls back to `say`
- **Music ducking** — a Core Audio process tap makes other apps quieter and muffled while Jarvis talks

## Layout

| Path | What |
|---|---|
| `pet/main.swift` | The app: HUD reactor, console (chat / tasks), scheduler, watchers |
| `pet/Ducker.swift` | Core Audio tap that ducks other apps' audio |
| `agenda.swift` | Small EventKit reader (calendar + reminders → JSON) |
| `jarvis.py` | Runs every minute: briefings, heads-ups, due reminders, mail watches |
| `speak.sh` | Speak a line (TTS + HUD + ducking); honours mute |
| `agent-hook.sh`, `agent_done.py` | Claude Code `Stop`/`Notification` hook → "Claude has finished in …" |
| `tts/server.py` | Local Kokoro TTS server (time-aware text normalisation) |
| `mail_*.applescript`, `mail_search.sh` | Mail.app unread list and search |
| `checklist.py`, `project_status.py` | Optional project integrations |
| `*.example.json` | Templates for your personal config (copy without `.example`) |

## Setup

1. **Build** (needs Xcode command-line tools, macOS 14+):
   ```bash
   ./build.sh            # optional: echo "<codesign identity>" > .sign_identity  (keeps permissions across rebuilds)
   ```
2. **Voice** (optional, ~350 MB):
   ```bash
   cd tts && python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
   curl -LO https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/kokoro-v1.0.onnx
   curl -LO https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/voices-v1.0.bin
   .venv/bin/python server.py      # or run it from a LaunchAgent
   ```
3. **Config** — copy the examples and edit:
   `projects.example.json → projects.json`, `calendars.example.json → calendars.json`, `watch.example.json → watch.json`.
4. **Chat** — Jarvis uses the Claude Code CLI. Run `claude setup-token` and save the token to `~/jarvis/.claude_token` (chmod 600).
5. **Claude Code notifications** — add `~/jarvis/agent-hook.sh` as a `Stop` and `Notification` hook in `~/.claude/settings.json`.
6. Launch `Jarvis.app` and allow Calendar, Reminders, Mail automation and System Audio Recording when asked.

The code assumes it lives in `~/jarvis`.
