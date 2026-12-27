#!/usr/bin/env bash
# Checks the pixel-office command on private servers with the installed Rex, which has no plugins.
set -euo pipefail
PROJECT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd); REX=${REX_BIN:-/usr/bin/rex}
unset REX_BLOCK REX_SESSION REX_CLIENT REX_SERVER REX_CONFIG
LAB=$(mktemp -d /tmp/pixeloffice.XXXXXX); pids=()
finish() { kill "${pids[@]}" 2>/dev/null || true; wait 2>/dev/null || true; rm -rf -- "$LAB"; }
trap finish EXIT
serve() { mkdir -p "$LAB/$1"; "$REX" server run --listen "unix://$LAB/$1.sock" --state-dir "$LAB/$1" --config "$LAB/none.lua" >>"$LAB/$1.log" 2>&1 & pids+=($!); }
serve near; serve far
r() { "$REX" --autostart=false -S "unix://$LAB/near.sock" "$@"; }
f() { "$REX" --autostart=false -S "unix://$LAB/far.sock" "$@"; }
until_ok() { local end=$((SECONDS + $1)); shift; until "$@" >/dev/null 2>&1; do if ((SECONDS >= end)); then echo "FAILED: $*" >&2; screen >&2 || true; return 1; fi; sleep 0.2; done; }
until_ok 10 r server status; until_ok 10 f server status
status() { printf '\\033]7501;%s\\033\\\\' "$1"; }
b64() { printf %s "$1" | base64 -w0; }
C=app=claude-code; ok() { echo "ok: $1"; }
agent() { "$1" run -s "$2" --focus=false --shell=none --json -- bash -c "printf '\\033]0;$3\\007$4'; exec sleep 1000" | jq -r '.block_ids[0]'; }
A=$(r new alpha --json | jq -r .session_id); B=$(r new beta --json | jq -r .session_id); W=$(f new faraway --json | jq -r .session_id)
A1=$(agent r "$A" "Fix login" "$(status "state=working:$C:msg=$(b64 "Running the tests")")$(status "state=working:id=h1:$C:title=$(b64 "Check keys")")")
B1=$(agent r "$B" "Clean up" "$(status "state=blocked:kind=permission:$C:msg=$(b64 "Delete the file?")")")
agent f "$W" "Remote job" "$(status "state=working:$C")" >/dev/null

# What someone types in a pane, or after "!" in Claude Code.
po() { REX_BLOCK=$1 PO_SERVER="unix://$LAB/near.sock" PO_REX=$REX "$PROJECT/pixel-office" "${@:2}"; }
blocks() { r api call -s "$A" session.list_blocks | jq -r "$1"; }
O=; find_office() { O=$(blocks '[.blocks[] | select(.label == "▦ Pixel Office")] | if length == 1 then .[0].block_id else empty end'); [[ $O ]]; }
screen() { r capture -s "$A" -b "$O" --trim; }
shows() { screen | grep -qF -- "$1"; }
key() { r send-key -s "$A" -b "$O" "$1"; }
window_of() { blocks ".blocks[] | select(.block_id == \"$1\") | .window_id"; }
together() { [[ $(window_of "$O") == "$(window_of "$1")" ]]; }
focused() { r session inspect "$1" --json | jq -e --arg b "$2" '.active_window_id as $w|.windows[]|select(.window_id==$w)|.focused_block_id==$b'; }
SHELL1=$(blocks '.blocks[0].block_id')
po "$SHELL1" | grep -q 'open on the right'; until_ok 5 find_office; together "$SHELL1"; ok "opens beside the pane you're in"
for t in "PIXEL OFFICE" "1 needs you" "Fix login"; do until_ok 10 shows "$t"; done; ok "shows agents from every session, without plugins"
key n; until_ok 5 shows "Clean up"; until_ok 5 shows "needs your"; ok "n selects who needs you"
key enter; until_ok 5 focused "$B" "$B1"; until_ok 5 shows "Ready in session beta"; ok "enter goes to an agent in another session"
key l; until_ok 5 shows "● Fix login"; row=$(screen | grep -n '● Fix login' | cut -d: -f1)
click() { r send -s "$A" -b "$O" "$(printf '\033[<0;%d;%dM\033[<0;%d;%dm' 6 "$1" 6 "$1")"; }
click "$row"; until_ok 5 shows "working: Run"; ok "l shows the list, and a click selects"
click "$row"; until_ok 5 focused "$A" "$A1"; until_ok 5 together "$A1"; ok "a second click goes there, and the office comes along"
key l; before=$(screen); key s; sleep 1; [[ $(screen) != "$before" ]]; ok "s changes the size"
D1=$(r split -s "$A" -b "$A1" --focus=false --label pixel-office --shell=none --json -- sleep 1000 | jq -r '.. | strings | select(startswith("block:"))' | head -1)
po "$A1" | grep -q hidden; none() { ! find_office; }; until_ok 5 none; r block inspect -s "$A" "$D1" >/dev/null; r block close -s "$A" "$D1"; ok "the same command hides it, and no other pane with a similar name"
po "$SHELL1" 'odd"na\me' >/dev/null; until_ok 5 find_office; until_ok 15 shows "no answer from odd"; r block close -s "$A" "$O"; until_ok 5 none; ok "an odd server name is harmless"
po "$SHELL1" "unix://$LAB/far.sock" >/dev/null; until_ok 5 find_office; until_ok 10 shows "Remote job"; until_ok 5 shows "faraway"; ! shows "Fix login"; ok "shows another server's agents"
key enter; until_ok 5 shows "Ready on"; ok "enter prepares the pane on the other server"
kill "${pids[1]}"; until_ok 25 shows "no answer from"; serve far; until_ok 10 f server status; agent f "$W" "Second job" "$(status "state=working:$C")" >/dev/null; until_ok 25 shows "Second job"; ok "comes back when the other server does"
key q; until_ok 5 none; ok "q closes it"
[[ $(r api call -s "$A" session.list_blocks | jq '.blocks | length') == 2 ]]; ok "other panes were left alone"
cat "$LAB"/*.log | grep -iE 'panic|lua.*error' && exit 1
echo "All checks passed in ${SECONDS}s."
