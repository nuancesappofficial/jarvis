#!/bin/zsh
# Jarvis mail search: mail_search.sh "<keyword>" [days=30] [n → show body of result #n]
open -gj -a Mail
exec osascript "${0:A:h}/mail_search.applescript" "$@"
