# A private Rex server for tests. It never touches your own Rex server or sessions.
set -euo pipefail
PROJECT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
REX=${REX_BIN:-$HOME/.local/opt/rex/1.1.0-preview.4/rex}
FLAVOR=local.pixeloffice.office
unset REX_BLOCK REX_SESSION REX_CLIENT REX_SERVER REX_CONFIG
LAB=$(mktemp -d /tmp/pixeloffice.XXXXXX)
mkdir -p "$LAB/cfg" "$LAB/state"
ln -s "$PROJECT" "$LAB/cfg/pixel-office"
cp "$PROJECT/config/init.lua" "$LAB/cfg/init.lua"
"$REX" server run --listen "unix://$LAB/s.sock" --state-dir "$LAB/state" --config "$LAB/cfg/init.lua" >"$LAB/log" 2>&1 &
SERVER=$!
finish() {
  kill "$SERVER" 2>/dev/null || true
  wait "$SERVER" 2>/dev/null || true
  if [[ $LAB == /tmp/pixeloffice.* ]]; then rm -rf -- "$LAB"; fi
}
trap finish EXIT
r() { "$REX" --autostart=false -S "unix://$LAB/s.sock" "$@"; }
# until_ok SECONDS COMMAND...: repeats a check until it passes.
until_ok() {
  local end=$((SECONDS + $1)); shift
  until "$@" >/dev/null 2>&1; do
    if ((SECONDS >= end)); then echo "FAILED: $*" >&2; return 1; fi
    sleep 0.2
  done
}
ready() { r server status | grep -q 'pixel-office: running'; }
until_ok 15 ready
status() { printf '\\033]7501;%s\\033\\\\' "$1"; } # an escape for printf
b64() { printf %s "$1" | base64 -w0; }
# agent SESSION ESCAPES: a terminal that reports a status and then waits.
agent() { r run -s "$1" --focus=false --shell=none --json -- bash -c "printf '$2'; exec sleep 1000" | jq -r '.block_ids[0]'; }
office() { # office SESSION COLUMNS ROWS
  local id; id=$(r block new -s "$1" "$FLAVOR")
  r block call -s "$1" -b "$id" resize "{\"columns\":$2,\"rows\":$3}" >/dev/null
  echo "$id"
}
