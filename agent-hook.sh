#!/bin/zsh
# Claude Code hook (Stop + Notification): hand off to agent_done.py in the background so Claude isn't slowed down.
[[ -n "$JARVIS_CHAT" ]] && { cat >/dev/null; exit 0; }   # ignore Jarvis's own chat calls
TMP=$(mktemp /tmp/jarvis-hook.XXXXXX)
cat > "$TMP"
nohup /usr/bin/python3 "${0:A:h}/agent_done.py" "$TMP" >/dev/null 2>&1 &
exit 0
