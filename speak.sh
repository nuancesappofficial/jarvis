#!/bin/zsh
# Jarvis voice: shows the HUD, Jarvis.app ducks other audio, speaks.
# Usage: speak.sh "text"   (optional env JARVIS_MOOD=info|alert|done)
DIR="${0:A:h}"
VOICE="${JARVIS_VOICE:-$(cat "$DIR/voice.txt" 2>/dev/null || echo bm_george)}"   # Kokoro: bm_george | bm_lewis | bm_daniel | bm_fable
SPEED="${JARVIS_SPEED:-1.0}"
VOLUME="${JARVIS_VOLUME:-2.2}"   # 1.0 = normal; >1 boosts Jarvis over the music
MOOD="${JARVIS_MOOD:-info}"
TEXT="${*//$'\n'/ }"
[[ -z "$TEXT" ]] && exit 0
[[ -f "$DIR/muted" ]] && exit 0   # mute: stay silent and inactive
LOCK=/tmp/jarvis-speak.lock
for i in {1..200}; do mkdir "$LOCK" 2>/dev/null && break; sleep 0.3; done
hud() { local t="${2//\\/\\\\}"; t="${t//\"/\\\"}"
  printf '{"state":"%s","mood":"%s","text":"%s"}' "$1" "$MOOD" "$t" > "$DIR/hud.json.tmp" && mv "$DIR/hud.json.tmp" "$DIR/hud.json"; }
WAV="/tmp/jarvis-$$.wav"
cleanup() { hud idle ""; rm -f "$WAV"; rmdir "$LOCK" 2>/dev/null; }
trap cleanup EXIT INT TERM
# Natural voice from the local Kokoro server; fall back to macOS "say" if it's down.
if ! curl -sf --max-time 20 -X POST --data-binary "$TEXT" "http://127.0.0.1:8765/?voice=$VOICE&speed=$SPEED" -o "$WAV"; then
  rm -f "$WAV"; WAV="/tmp/jarvis-$$.aiff"; say -v Daniel -o "$WAV" "$TEXT"
fi
hud speaking "$TEXT"   # Jarvis.app pushes other audio back (quieter + muffled)
sleep 0.4              # let the music fade back before speaking
afplay -v "$VOLUME" "$WAV"
