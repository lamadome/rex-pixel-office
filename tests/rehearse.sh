#!/usr/bin/env bash
# Rehearses switch.sh and rollback.sh on a throwaway service that starts on the installed Rex.
# usage: rehearse.sh [normal|open|early|broken|unmanaged]   Without a case, all run at once.
set -euo pipefail
export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
unset REX_BLOCK REX_SESSION REX_CLIENT REX_SERVER REX_CONFIG
SELF=$(readlink -f "$0"); P=$(dirname "$(dirname "$SELF")")
CASE=${1:-}
if [[ ! $CASE ]]; then
  out=$(mktemp -d /tmp/porehearse.XXXXXX); failed=0
  # When interrupted, let every case remove its own service first.
  trap 'kill $(jobs -p) 2>/dev/null || true; wait || true; rm -rf -- "$out"' EXIT; trap 'exit 130' INT TERM
  one() { if "$SELF" "$1" >"$out/$1" 2>&1; then grep '^ok' "$out/$1"; else echo "FAILED: $1"; cat "$out/$1"; return 1; fi; }
  some() { local c bad=0; for c in "$@"; do one "$c" & wait $! || bad=1; done; return $bad; }
  # Two at a time, to leave room for other work on the machine.
  some normal early & x=$!; some open broken unmanaged & y=$!
  wait $x || failed=1; wait $y || failed=1
  ((failed)) && exit 1; echo "Rehearsal passed in ${SECONDS}s."; exit
fi

T=$(mktemp -d /tmp/porehearse.XXXXXX)
NAME=pixel-office-rehearsal-$$.service; FILE=$HOME/.config/systemd/user/$NAME
APP=
finish() {
  rm -f "$T/app"
  [[ $APP ]] && wait "$APP" 2>/dev/null
  systemctl --user stop "${NAME%.service}-switch-*" 2>/dev/null || true
  systemctl --user stop "$NAME" 2>/dev/null || true
  r server stop >/dev/null 2>&1 || true
  rm -f "$FILE" "$FILE.d/pixel-office.conf"; rmdir "$FILE.d" 2>/dev/null || true
  systemctl --user daemon-reload
  if [[ $T == /tmp/porehearse.* ]]; then rm -rf -- "$T"; fi
}
trap finish EXIT; trap "exit 130" INT TERM
export PO_UNIT=$NAME PO_STATE=$T/state PO_SOCKET=$T/s.sock PO_CONFIG=$T/cfg PO_BIN=$T/bin PO_KEEP=$T/keep PO_WAIT=60
export PO_ARGS="--listen unix://$T/s.sock --state-dir $T/state --config $T/cfg/init.lua"
export PO_APPS="test -e $T/app && echo 1 || echo 0"
mkdir -p "$T/state" "$T/cfg" "$T/keep" "$(dirname "$FILE")"
printf '[Service]\nExecStart=/usr/bin/rex server run --log-format text %s\nKillMode=mixed\n' "$PO_ARGS" >"$FILE"
systemctl --user daemon-reload
r() { /usr/bin/rex --autostart=false -S "unix://$T/s.sock" "$@"; }
up() { for _ in $(seq 60); do r server status >/dev/null 2>&1 && return; sleep 0.25; done; return 1; }
version() { r server status | sed -n 's/^version: //p'; }
login_server() { setsid /usr/bin/rex server run --exit-empty $PO_ARGS >>"$T/login.log" 2>&1 & }
# An open app behind the login server: whenever Rex is gone, it starts the old Rex at once.
open_app() {
  touch "$T/app"
  while [[ -e $T/app ]]; do
    if ! [[ -S $T/s.sock ]] || ! r server status >/dev/null 2>&1; then login_server; sleep 0.3; fi
    sleep 0.05
  done &
  APP=$!
}
said() { grep -q -- "$1" "$T/keep/switch.log" 2>/dev/null; }
until_said() { for _ in $(seq 480); do said "$1" && return; said 'STOPPED' && break; sleep 0.25; done; cat "$T/keep/switch.log"; return 1; }
clean() { [[ ! -e $T/bin/rex && ! -e $T/cfg/init.lua && ! -e $T/cfg/pixel-office && ! -e $FILE.d ]]; }
NEW_DONE='DONE: Rex 1.1.0-preview.4, 2 sessions'; OLD_DONE='DONE: Rex 1.0.1, 2 sessions'

if [[ $CASE == unmanaged ]]; then login_server; else systemctl --user start "$NAME"; fi
up
one=$(r new one --json | jq -r .session_id); r new two >/dev/null; r window new notes -s "$one" --json >/dev/null
panes() { r block ls -s "$one" -q --short=false; }
before=$(panes)
revision() { r session inspect "$one" --json | jq .revision; } # must never go down: apps ignore older ones

case $CASE in
normal)
  busy=$(r run -s "$one" --shell=none --json -- bash -c 'printf "\033]7501;state=working:app=claude-code\033\\"; exec sleep 1000' | jq -r '.block_ids[0]'); sleep 1
  if "$P/tools/switch.sh"; then exit 1; fi; echo "ok: refuses while an agent is busy"
  r block close -s "$one" "$busy"; sleep 0.5
  "$P/tools/switch.sh"; until_said "$NEW_DONE"; [[ $(panes) == "$before" ]]; echo "ok: switched, with the same tabs and panes"
  "$T/bin/rex" --autostart=false -S "unix://$T/s.sock" do pixel_office -s "$one" >/dev/null
  r block ls -s "$one" | grep pixeloffice >/dev/null; echo "ok: the Pixel Office action works"
  r window new later -s "$one" --json >/dev/null; high=$(revision)
  "$P/tools/rollback.sh"; until_said "$OLD_DONE"; up; clean
  [[ $(panes | head -n "$(wc -l <<<"$before")") == "$before" && $(panes | wc -l) == $(($(wc -l <<<"$before") + 1)) ]]
  echo "ok: rolled back, with later tabs kept and nothing left behind"
  (($(revision) > high)); echo "ok: version numbers only go up"
  ;;
open) # the app stays open for a while, then for too long
  open_app; "$P/tools/switch.sh"; sleep 6
  [[ $(version) == 1.0.1 ]]; ! said 'Stopping it'; echo "ok: waits while an app is open"
  rm "$T/app"; until_said "$NEW_DONE"; [[ $(panes) == "$before" ]]; echo "ok: switches once the app is closed"
  open_app; PO_WAIT=4 "$P/tools/rollback.sh"; for _ in $(seq 60); do said STOPPED && break; sleep 0.25; done
  said 'stayed open'; [[ $(version) == 1.1.0-preview.4 ]]; echo "ok: gives up without changes if an app stays open"
  ;;
early) # the app comes back in the middle of the switch
  "$P/tools/switch.sh"; until_said 'Stopping it'; open_app; sleep 7; rm "$T/app"
  until_said "$NEW_DONE"; [[ $(panes) == "$before" ]]
  if said 'came back\|started again'; then echo "ok: recovers when an app comes back too early"; else echo "ok: the app came back, but too late to matter"; fi
  ;;
broken)
  high=$(revision); mkdir "$T/broken"; cp -r "$P"/{tools,config} "$T/broken/"; echo 'error("broken")' >"$T/broken/init.lua"
  "$T/broken/tools/switch.sh"; until_said "$OLD_DONE"; said "The plugin didn't start"; up; [[ $(panes) == "$before" ]]; clean; (($(revision) > high))
  echo "ok: a failed switch goes back by itself"
  ;;
unmanaged) # also: an app has seen higher numbers than Rex has now
  echo "$one 4" >"$T/keep/rounds"
  "$P/tools/switch.sh"; until_said "$NEW_DONE"; [[ $(panes) == "$before" ]]; (($(revision) >= 5000000000)); systemctl --user is-active --quiet "$NAME"
  echo "ok: also works when the login server started Rex, and catches up with what apps have seen"
  # Data that the old Rex can't use: the copy comes back, and numbers still go up.
  high=$(revision); r window new later -s "$one" --json >/dev/null
  PO_SESSIONS=3 "$P/tools/rollback.sh"; until_said "$OLD_DONE"; said "Putting back the copy"; up; [[ $(panes) == "$before" ]]; clean; (($(revision) > high))
  echo "ok: puts the copy back if the old Rex can't use the data"
  ;;
esac
