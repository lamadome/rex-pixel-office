#!/bin/bash
# Tries Pixel Office on a Mac in a separate test Rex. Your own Rex and its sessions aren't touched.
# usage: mac-test.sh         start it, with a session "pixel-test" and a few pretend agents
#        mac-test.sh remove  stop it and delete it
# Works with the old Bash that macOS has.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
T=$HOME/pixel-office-test
REX=$T/rex
SOCKET=$T/s.sock
COMMIT=7d21151e83b8e4add3ca8c690a676058c9d47a90
FILE=${PO_ZIP:-rex-darwin-universal.zip}
SUM=${PO_SUM:-de040e70e91d9add92b13412d21c8263b38ee1926b83b986b3ffc5e055bbbbee}
clean() { env -u REX_BLOCK -u REX_SESSION -u REX_CLIENT -u REX_SERVER -u REX_CONFIG "$@"; }
r() { clean "$REX" --autostart=false -S "unix://$SOCKET" "$@"; }
running() { [ -x "$REX" ] && r server status >/dev/null 2>&1; }

if [ "${1:-}" = remove ]; then
  [ -f "$T/.pixel-office-test" ] || { echo "There is no test in $T."; exit 1; }
  if running; then r server stop >/dev/null; fi
  for _ in $(seq 40); do running || break; sleep 0.25; done
  if running; then echo "STOPPED: the test Rex is still running. Nothing was deleted."; exit 1; fi
  rm -rf -- "$T"; echo "REMOVED $T. Also run: rex hosts remove pixel-test"; exit
fi

[ "$(uname -s)" = Darwin ] || [ -n "${PO_ZIP:-}" ] || { echo "This script is for a Mac."; exit 1; }
if [ -e "$T" ] && [ ! -f "$T/.pixel-office-test" ]; then echo "$T already exists and isn't mine. Nothing was changed."; exit 1; fi
mkdir -p "$T/state" "$T/config/pixel-office"; chmod 700 "$T"; touch "$T/.pixel-office-test"
if [ ! -x "$REX" ]; then
  echo "Downloading the Rex preview (57 MB)..."
  curl -fsSL --max-time 600 -o "$T/rex.zip" "https://blob.superlogical.com/download/rex/preview/$COMMIT/$FILE"
  echo "$SUM  $T/rex.zip" | shasum -a 256 -c - >/dev/null || { rm -f "$T/rex.zip"; echo "STOPPED: the download isn't the expected file."; exit 1; }
  unzip -qo "$T/rex.zip" rex -d "$T"; rm "$T/rex.zip"; chmod 755 "$REX"
fi
if ! running; then
  tar -xf "$HERE/pixel-office.tar" -C "$T/config/pixel-office"
  cp "$T/config/pixel-office/config/init.lua" "$T/config/init.lua"
  clean nohup "$REX" server run --listen "unix://$SOCKET" --state-dir "$T/state" --config "$T/config/init.lua" </dev/null >"$T/log" 2>&1 &
fi
ok=
for _ in $(seq 80); do if r server status 2>/dev/null | grep 'pixel-office: running' >/dev/null; then ok=1; break; fi; sleep 0.25; done
[ "$ok" ] || { echo "STOPPED: the test Rex or the plugin didn't start. The end of $T/log:"; tail -15 "$T/log"; exit 1; }

if ! r session inspect pixel-test >/dev/null 2>&1; then
  say() { printf %s "$1" | base64 | tr -d '\n'; }
  esc() { printf '\\033]7501;%s\\033\\\\' "$1"; }
  C=app=claude-code
  agent() { r run -s pixel-test --focus=false --shell=none -- bash -c "printf '\\033]0;$1\\007$2'; exec sleep 100000" >/dev/null; }
  r new pixel-test -c "$HOME" >/dev/null
  agent "Fix login" "$(esc "state=working:$C:msg=$(say "Running the tests")")$(esc "state=working:id=h1:$C:title=$(say "Check keys")")"
  agent "Clean up data" "$(esc "state=blocked:kind=permission:$C:msg=$(say "Delete old files?")")"
  agent "Write docs" "$(esc "state=idle:$C")"
  r do pixel_office -s pixel-test >/dev/null
fi
echo "READY. Now add it to your Rex app:"
echo "  rex hosts add pixel-test unix://$SOCKET"
