#!/bin/zsh
# Rebuild Jarvis.app and sign it with a stable identity so macOS keeps its permissions across rebuilds.
set -e
cd "${0:A:h}"
# Signing identity: put a certificate hash/name in .sign_identity (git-ignored) or JARVIS_SIGN_IDENTITY.
# A stable identity keeps macOS permissions across rebuilds; "-" (ad-hoc) works but re-asks after every build.
IDENTITY="${JARVIS_SIGN_IDENTITY:-$(cat .sign_identity 2>/dev/null || echo -)}"
swiftc -O pet/main.swift pet/Ducker.swift -o pet/Jarvis
swiftc -O agenda.swift -o Jarvis.app/Contents/MacOS/agenda
cp pet/Jarvis Jarvis.app/Contents/MacOS/Jarvis
codesign -s "$IDENTITY" -f --deep --timestamp=none Jarvis.app
pkill -f Jarvis.app/Contents/MacOS/Jarvis || true
sleep 2
open Jarvis.app
echo "Jarvis rebuilt and restarted."
