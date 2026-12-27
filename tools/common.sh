# Shared by switch.sh and rollback.sh. The PO_ variables exist for the rehearsal.
set -euo pipefail
export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
PROJECT=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)
VERSION=1.1.0-preview.4
NEW=$HOME/.local/opt/rex/$VERSION/rex
OLD=/usr/bin/rex
UNIT=${PO_UNIT:-rex.service}
STATE=${PO_STATE:-$HOME/.local/state/rex}
SOCKET=${PO_SOCKET:-$XDG_RUNTIME_DIR/rex/server.sock}
CONFIG=${PO_CONFIG:-$HOME/.config/rex}
BIN=${PO_BIN:-$HOME/.local/bin}
KEEP=${PO_KEEP:-$HOME/.local/state/pixel-office}
ARGS=${PO_ARGS:-}
DROPIN=$HOME/.config/systemd/user/$UNIT.d/pixel-office.conf
LOG=$KEEP/switch.log
WAIT=${PO_WAIT:-600} # seconds to wait for the apps to close
umask 077
mkdir -p "$KEEP"

say() { echo "$(date +%H:%M:%S) $*"; }
die() { say "STOPPED: $*"; exit 1; }
ask() { env -u REX_BLOCK -u REX_SESSION -u REX_CLIENT "$1" --autostart=false -S "unix://$SOCKET" "${@:2}"; }
field() { ask "$NEW" server status 2>/dev/null | sed -n "s/^$1: //p"; }
sessions() { ask "$NEW" api call session.list | jq '.sessions | length'; }

# Runs this script again outside Rex, so stopping Rex doesn't stop the script.
detach() {
  [[ ${PO_DETACHED:-} ]] && return
  local pass=(); local v
  for v in PO_SESSIONS PO_CHATS PO_UNIT PO_STATE PO_SOCKET PO_CONFIG PO_BIN PO_KEEP PO_ARGS PO_APPS PO_WAIT; do
    [[ ${!v:-} ]] && pass+=("--setenv=$v=${!v}")
  done
  : >"$LOG"
  systemd-run --user --quiet --collect --unit="${UNIT%.service}-switch-$(date +%s)-$$" "${pass[@]}" --setenv=PO_DETACHED=1 \
    --property="StandardOutput=append:$LOG" --property="StandardError=append:$LOG" -- /bin/bash "$(readlink -f "$0")" "$@"
  echo "Ready. Nothing has changed yet. Now:"
  echo "  1. Quit Rex on every Mac, iPhone and iPad (quit the app, not only its window)."
  echo "  2. Wait one minute, then open Rex again."
  echo "It gives up without changes if Rex stays open for $((WAIT / 60)) minutes. The result is in $LOG"
  exit 0
}

# How many Rex apps are connected. Commands and plugins on this machine don't count.
apps() {
  if [[ ${PO_APPS:-} ]]; then bash -c "$PO_APPS"; return; fi
  ask "$NEW" api call client.list |
    jq '[.clients[] | select(.connection_state == "connected") | select(.info.kind == "app" or .principal.transport != "unix")] | length'
}

# Waits until no app has been connected for three seconds. An app that is still open reconnects
# at once when Rex stops, and the login server then starts the old Rex before the new one can.
wait_for_apps() {
  local end=$((SECONDS + WAIT)) quiet=0 n
  say "Waiting until Rex is closed on every device."
  while ((quiet < 6)); do
    ((SECONDS < end)) || return 1
    n=$(apps 2>/dev/null) || n=unknown
    if [[ $n == 0 ]]; then quiet=$((quiet + 1)); else quiet=0; fi
    sleep 0.5
  done
}

# Lists agents that are working or waiting for an answer. Fails if there are any.
idle() {
  local session block reply found busy=0
  while read -r session; do
    while read -r block; do
      reply=$(ask "$NEW" block call -s "$session" -b "$block" program_status 2>/dev/null) || continue
      found=$(jq '[.records[]? | select(.state == "working" or .state == "blocked")] | length' <<<"$reply")
      if ((found)); then busy=$((busy + found)); echo "busy: $block ($found)"; fi
    done < <(ask "$NEW" api call -s "$session" session.list_blocks | jq -r '.blocks[].block_id')
  done < <(ask "$NEW" api call session.list | jq -r '.sessions[].session_id')
  ((busy == 0))
}

# Lists Claude chats that Rex couldn't bring back after a restart. Fails if there are any.
returns() {
  local session block bad=0
  while read -r session; do
    while read -r block; do
      [[ $(ask "$NEW" block call -s "$session" -b "$block" process 2>/dev/null | jq -r '.foreground.argv0 // ""') =~ (^|/)claude$ ]] || continue
      if ! ask "$NEW" block call -s "$session" -b "$block" program_resume_records | jq -e 'any(.records[]?; .chosen and .trusted)' >/dev/null; then
        bad=1; echo "won't come back: the Claude chat in $block"
      fi
    done < <(ask "$NEW" api call -s "$session" session.list_blocks | jq -r '.blocks[].block_id')
  done < <(ask "$NEW" api call session.list | jq -r '.sessions[].session_id')
  ((bad == 0))
}
CHATS='Rex could not reopen these chats. Run "rex skill setup --agent claude", then quit each chat and start it again with "claude --resume". Or use --force.'

# Stops Rex, whether the service or the login server started it, and waits until it has saved and ended.
stop_rex() {
  local pid; pid=$(field pid || true)
  if [[ $pid ]]; then note_rounds; fi
  systemctl --user stop "$UNIT" 2>/dev/null || true
  if [[ $pid ]] && kill -0 "$pid" 2>/dev/null; then ask "$NEW" server stop >/dev/null 2>&1 || true; fi
  for _ in $(seq 100); do
    if [[ ! $pid ]] || ! kill -0 "$pid" 2>/dev/null; then break; fi
    sleep 0.1
  done
  if [[ $pid ]] && kill -0 "$pid" 2>/dev/null; then return 1; fi
  [[ -z $(field pid || true) ]] # another one may have started meanwhile
}

# Stops Rex for good: if an app came back and started it again, waits for the apps and repeats.
stop_and_hold() {
  for _ in 1 2 3; do
    stop_rex && return 0
    say "Rex was started again by an app."
    wait_for_apps || return 1
  done
  return 1
}

# Every start raises a number that Rex keeps for each session. An app ignores a session whose number
# went down, so going back to an old copy of the data makes tabs look stuck.
rounds() { # lines of "SESSION NUMBER"
  local session
  ask "$NEW" api call session.list | jq -r '.sessions[].session_id' | while read -r session; do
    echo "$session $(ask "$NEW" session inspect "$session" --json | jq '.revision / 1000000000 | floor')"
  done
}
# Remembers the highest number of every session.
note_rounds() {
  local now; now=$(rounds 2>/dev/null) || return 0
  touch "$KEEP/rounds"
  { cat "$KEEP/rounds"; echo "$now"; } | awk 'NF == 2 && (!($1 in top) || $2 > top[$1]) { top[$1] = $2 } END { for (s in top) print s, top[s] }' >"$KEEP/rounds.new"
  mv "$KEEP/rounds.new" "$KEEP/rounds"
}
# Fails if a session's number isn't above the remembered one.
ahead() {
  touch "$KEEP/rounds"
  rounds | awk -v seen="$KEEP/rounds" 'BEGIN { while ((getline line < seen) > 0) { split(line, f, " "); top[f[1]] = f[2] } }
    ($1 in top) && $2 <= top[$1] { behind = 1 } END { exit behind }'
}
# How many programs, such as Claude chats, Rex can bring back.
chats() {
  local session block
  ask "$NEW" api call session.list | jq -r '.sessions[].session_id' | while read -r session; do
    ask "$NEW" api call -s "$session" session.list_blocks | jq -r '.blocks[].block_id' | while read -r block; do
      ask "$NEW" block call -s "$session" -b "$block" program_resume_records 2>/dev/null | jq 'select(any(.records[]?; .chosen and .trusted)) | 1'
    done
  done | wc -l
}
# Restarts until every session's number is above any that an app has seen. usage: catch_up VERSION CHATS
catch_up() {
  for _ in $(seq 12); do
    # Chats must be back first, or stopping again would lose them.
    for _ in $(seq 80); do (($(chats) >= $2)) && break; sleep 0.5; done
    if (($(chats) < $2)); then say "Not all Claude chats are back yet. Check them by hand."; return 0; fi
    if ahead; then return 0; fi
    stop_and_hold && start_as "$1" || return 1
  done
  say "If an app shows wrong tabs, move them to a new session."
}

# Starts the service and makes sure that it, and not another Rex server, owns the socket.
start_as() { # VERSION
  local pid
  for _ in 1 2 3; do
    systemctl --user reset-failed "$UNIT" 2>/dev/null || true
    systemctl --user start "$UNIT" 2>/dev/null || true
    for _ in $(seq 40); do
      pid=$(field pid || true)
      if [[ $pid ]]; then
        if [[ $pid == "$(systemctl --user show -p MainPID --value "$UNIT")" && $(field version) == "$1" ]]; then return 0; fi
        break
      fi
      sleep 0.25
    done
    if [[ ! $pid ]]; then return 1; fi # it can't start at all
    say "An app came back too early and started Rex $(field version || true)."
    wait_for_apps || return 1
    stop_rex || true
  done
  return 1
}
