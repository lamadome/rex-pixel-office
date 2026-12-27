#!/usr/bin/env bash
# CPU and memory with a few and with many agents. usage: load.sh AGENTS
source "$(dirname "$0")/lib.sh"
N=${1:-30}
A=$(r new alpha --json | jq -r .session_id)
words=("Reading files" "Running tests" "Writing code")
for ((i = 0; i < N; i += 5)); do
  s=$(r new "team $((i / 5))" --json | jq -r .session_id)
  for ((j = i; j < i + 5 && j < N; j++)); do
    agent "$s" "$(status "state=working:app=claude-code:msg=$(b64 "${words[j % 3]}")")" >/dev/null &
  done; sleep 0.5
done
O=$(office "$A" 200 90)
P=$(r server status | sed -n 's/.*pixel-office: running (pid \([0-9]*\).*/\1/p')
cpu() { awk '{ print $14 + $15 }' "/proc/$1/stat"; }
measure() {
  local a b c d; a=$(cpu "$P"); c=$(cpu "$SERVER"); sleep 10; b=$(cpu "$P"); d=$(cpu "$SERVER")
  echo "$N agents, $1: plugin $(((b - a) / 10))% CPU, server $(((d - c) / 10))% CPU, plugin memory $(awk '/VmRSS/ { print int($2 / 1024) }' "/proc/$P/status") MB"
}
sleep 3; echo "agents seen: $(r block call -s "$A" -b "$O" status | jq '"\(.count), list: \(.list)"')"
measure hidden
# No client is attached here, so Rex draws about once a second. In an open pane it draws up to 6 times.
# The fastest frame counts: other programs on the machine can only make a frame slower.
for _ in $(seq 20); do sleep 0.9; r block call -s "$A" -b "$O" status | jq .draw_ms || exit 1; done |
  jq -s 'min | "fastest frame \(. * 10 | round / 10) ms, so an open pane costs about \([. * 0.6, 15] | min | round)% of one CPU"'
