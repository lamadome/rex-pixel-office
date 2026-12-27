#!/usr/bin/env bash
# Redraws screenshot.png from invented agents, on a private Rex server.
source "$(dirname "$0")/../tests/lib.sh"
C=app=claude-code
title() { printf '\\033]0;%s\\007' "$1"; }
A=$(r new website --json | jq -r .session_id); B=$(r new backend --json | jq -r .session_id)
agent "$A" "$(title "Fix login")$(status "state=working:$C:msg=$(b64 "Running the tests")")" >/dev/null
agent "$A" "$(title "New menu")$(status "state=idle:$C")" >/dev/null
agent "$B" "$(title "Clean up data")$(status "state=blocked:kind=permission:$C:msg=$(b64 "Delete old files?")")" >/dev/null
agent "$B" "$(title "Search speed")$(status "state=working:$C:msg=$(b64 "Reading notes")")$(status "state=working:id=h1:$C:title=$(b64 "Check index")")$(status "state=error:id=h2:$C:title=$(b64 "Benchmark")")" >/dev/null
agent "$B" "$(title "Write docs")$(status "state=done:$C")" >/dev/null
O=$(office "$A" 102 22)
sleep 5
r send-key -s "$A" -b "$O" n
sleep 1
r capture -s "$A" -b "$O" --format=vt >"$LAB/shot"
python3 "$PROJECT/tools/screenshot.py" "$PROJECT/screenshot.png" <"$LAB/shot"
