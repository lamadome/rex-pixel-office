#!/usr/bin/env bash
# All checks, on a private Rex server. Takes well under a minute.
source "$(dirname "$0")/lib.sh"
r do "$PROJECT/tests/unit.lua" dir="$PROJECT"

A=$(r new alpha --json | jq -r .session_id); B=$(r new beta --json | jq -r .session_id)
C="app=claude-code"
A1=$(agent "$A" "\\033]0;* Fix login\\007$(status "state=working:$C:msg=$(b64 'Running the tests')")")
A2=$(agent "$A" "$(status "state=idle:$C")")
B1=$(agent "$B" "$(status "state=blocked:kind=permission:$C:msg=$(b64 'Delete the file?')")")
B2=$(agent "$B" "$(status "state=working:$C:msg=$(b64 'Reading notes')")$(status "state=working:id=h1:$C:title=$(b64 'Check keys')")$(status "state=error:id=h2:$C:title=$(b64 'Broken one')")")
B3=$(agent "$B" "$(status "state=done:$C")")
agent "$B" "$(status "state=working:app=cargo")" >/dev/null # not an agent
O=$(office "$A" 102 50); S=$(office "$A" 30 12)

look() { r block call -s "$A" -b "$O" status; }
is() { look | jq -e "$1"; }
who() { printf '.agents[]|select(.id=="%s")' "$1"; }
screen() { r capture -s "$A" -b "${1:-$O}" --trim; }
shows() { screen "${2:-$O}" | grep -qF -- "$1"; }
key() { r send-key -s "$A" -b "$O" "$1"; }
ok() { echo "ok: $1"; }

until_ok 10 is '.count == 7 and .needs_you == 2'; ok "finds every agent and helper, in every session"
for want in "$A1 run" "$A2 relax" "$B1 wait" "$B2 read" "$B2/h1 type" "$B2/h2 wait"; do
  until_ok 10 is "$(who "${want% *}")|.pose == \"${want#* }\""
done; ok "poses match the reports"
is "$(who "$A1")|.name == \"Fix login\"" >/dev/null; ok "names come from the terminal title"
for text in "PIXEL OFFICE" "2 need you" "alpha" "beta" "Fix login" "Check keys"; do until_ok 5 shows "$text"; done; ok "the office shows them"
until_ok 5 is '.list == false'; small_lists() { r block call -s "$A" -b "$S" status | jq -e '.list'; }; until_ok 5 small_lists; until_ok 5 shows "Fix login" "$S"; ok "a small pane shows a list"

key n; until_ok 5 is "$(who "$B1")|.selected"; until_ok 5 shows "needs your approval: Delete the file?"; ok "n selects who needs you"
key enter
focused() { r session inspect "$1" --json | jq -e --arg b "$2" '.active_window_id as $w|.windows[]|select(.window_id==$w)|.focused_block_id==$b'; }
until_ok 5 focused "$B" "$B1"; until_ok 5 shows "Ready in session beta"; ok "enter goes to an agent in another session"
key left; key left; until_ok 5 is "$(who "$A1")|.selected"; key enter; until_ok 5 focused "$A" "$A1"; ok "enter goes to an agent in this session"
click() { r send -s "$A" -b "$O" "$(printf '\033[<0;%d;%dM\033[<0;%d;%dm' "$1" "$2" "$1" "$2")"; }
read -r row col < <(screen | awk '{ i = index($0, "Check keys"); if (i) { print NR, i; exit } }')
click "$col" "$row"; until_ok 5 is "$(who "$B2/h1")|.selected"; ok "a click selects"
key l; until_ok 5 is '.list'; key l; until_ok 5 is '.list | not'; ok "l switches to the list and back"

key s; until_ok 5 is '.large'; until_ok 5 shows "Check keys"; key s; until_ok 5 is '.large | not'; ok "s changes the size"

beside() { r block ls -s "$B" | grep -c pixeloffice; }
count() { [[ $(beside) == "$1" ]]; }
in_window() { r session inspect "$B" --json | jq -e --arg a "$1" '[.windows[] | [.. | .flavor? // empty] as $f | [.. | .block_id? // empty] as $b | select(($b | index($a)) and ($f | index("local.pixeloffice.office")))] | length == 1'; }
r focus -s "$B" "$B3" >/dev/null; r do pixel_office -s "$B" >/dev/null; until_ok 5 in_window "$B3"; ok "opens beside the pane you're in"
OFF=$(r api call -s "$B" session.list_blocks | jq -r '.blocks[] | select(.flavor == "local.pixeloffice.office") | .block_id')
r block call -s "$B" -b "$OFF" resize '{"columns":35,"rows":50}' >/dev/null
picked() { r block call -s "$B" -b "$OFF" status | jq -e --arg id "$1" '.agents[] | select(.id == $id) | .selected'; }
until_ok 10 picked "$A1"; for _ in 1 2; do r send-key -s "$B" -b "$OFF" down; done; for _ in $(seq 8); do picked "$B1" >/dev/null && break; r send-key -s "$B" -b "$OFF" right; sleep 0.3; done
r send-key -s "$B" -b "$OFF" enter; until_ok 5 in_window "$B1"; until_ok 5 focused "$B" "$B1"; ok "the office comes along when you go to an agent"
r do pixel_office -s "$B" >/dev/null; until_ok 5 count 0; ok "the same command hides it"

EVIL=$(agent "$A" "$(status "state=working:$C:id=e1:title=$(b64 "$(printf 'bad\xe2\x80\xaename')")")$(status "state=working:$C")")
until_ok 10 is "$(who "$EVIL/e1")|.name == \"badname\""; ok "odd text is harmless"
r block close -s "$A" "$EVIL"
r block close -s "$B" "$B2"; until_ok 10 is '.count == 4 and .needs_you == 1'; ok "agents leave when their terminal closes"
r kill "$B"; until_ok 10 is '.count == 2 and .needs_you == 0'; ok "a closed session loses its room"
key l; until_ok 5 is '.list'; sleep 2.5 # Rex saves a block's state after about two seconds
r api call server.plugin_restart '{"name":"pixel-office"}' >/dev/null; until_ok 15 is '.count == 2 and .list'; ok "comes back after a plugin restart"
r session inspect "$A" --json | jq -e --arg b "$A1" '[.. | .block_id? // empty] | index($b)' >/dev/null; ok "agents were left alone"
if grep -E 'level=(WARN|ERROR).*plugin=pixel-office' "$LAB/log"; then echo "FAILED: the plugin logged a problem"; exit 1; fi
key q 2>/dev/null || true # the pane can be gone before the key is answered
gone() { ! r block inspect -s "$A" "$O"; }; until_ok 5 gone; ok "q closes the office"
echo "All checks passed in ${SECONDS}s."
