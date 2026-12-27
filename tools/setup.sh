#!/usr/bin/env bash
# Installs or updates Pixel Office for the account that runs it, from the pixel-office.tar next to it.
# First time: also downloads and checks the Rex preview. It doesn't touch the running Rex.
# Update: swaps the plugin files and reloads the plugin. Rex keeps running, and so do your chats.
set -euo pipefail
HERE=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
VERSION=1.1.0-preview.4
URL=https://blob.superlogical.com/download/rex/preview/7d21151e83b8e4add3ca8c690a676058c9d47a90/rex-linux-amd64.tar.gz
SUM=72d7f048dcc5c49496a45f9fd1399664519442bbaf989ec31283f5bc3dd54eb6
PROJECT=$HOME/GitHub/rex-pixel-office
REX=$HOME/.local/opt/rex/$VERSION
CONFIG=$HOME/.config/rex
KEEP=$HOME/.local/state/pixel-office
for tool in jq curl tar systemd-run; do command -v "$tool" >/dev/null || { echo "Missing: $tool"; exit 1; }; done
[[ $(uname -m) == x86_64 ]] || { echo "This needs a 64-bit Intel or AMD machine."; exit 1; }
[[ -e $PROJECT/.git ]] && { echo "$PROJECT is the original project, not a copy. Nothing was changed."; exit 1; }
tmp=$(mktemp -d); trap 'rm -rf -- "$tmp"' EXIT

if [[ ! -x $REX/rex ]]; then
  echo "Downloading Rex $VERSION..."
  curl -fsSL --max-time 120 -o "$tmp/rex.tgz" "$URL"
  echo "$SUM  $tmp/rex.tgz" | sha256sum -c --quiet
  mkdir "$tmp/x"; tar -xzf "$tmp/rex.tgz" -C "$tmp/x"
  mkdir -p "$REX"; find "$tmp/x" -type f -name 'rex*' -exec install -m 755 {} "$REX/" \;
fi
mkdir "$tmp/new"; tar -xf "$HERE/pixel-office.tar" -C "$tmp/new"
echo "Testing the new version on a private server..."
"$tmp/new/tests/run.sh" >"$tmp/log" 2>&1 || { cat "$tmp/log"; echo "STOPPED: a test failed. Nothing was changed."; exit 1; }
tail -1 "$tmp/log"

if [[ ! -e $PROJECT ]]; then
  mkdir -p "$(dirname "$PROJECT")"; mv "$tmp/new" "$PROJECT"
  echo "READY for account $(id -un). Your running Rex hasn't changed. Next: $PROJECT/tools/switch.sh"
  exit
fi

old=$KEEP/plugin-$(date +%Y%m%d-%H%M%S); mkdir -p "$KEEP"
own_config=; [[ -f $CONFIG/init.lua ]] && cmp -s "$CONFIG/init.lua" "$PROJECT/config/init.lua" && own_config=1
mv "$PROJECT" "$old"; mv "$tmp/new" "$PROJECT"
[[ $own_config ]] && cp "$PROJECT/config/init.lua" "$CONFIG/init.lua"
if [[ ! -e $CONFIG/pixel-office ]]; then echo "UPDATED. Next: $PROJECT/tools/switch.sh"; exit; fi

r() { env -u REX_BLOCK -u REX_SESSION -u REX_CLIENT -u REX_SERVER "$REX/rex" --autostart=false "$@"; }
load() {
  r config check && r config reload && r api call server.plugin_restart '{"name":"pixel-office"}' || return 1
  for _ in $(seq 40); do r server status | grep -q 'pixel-office: running' && return; sleep 0.25; done
  return 1
}
if ! r server status >/dev/null 2>&1; then echo "UPDATED. Rex isn't running; it uses the new version when it starts."
elif load >"$tmp/log" 2>&1; then echo "UPDATED. Rex kept running. The old version is in $old"
else
  cat "$tmp/log"
  mv "$PROJECT" "$tmp/failed"; mv "$old" "$PROJECT"
  [[ $own_config ]] && cp "$PROJECT/config/init.lua" "$CONFIG/init.lua"
  load >/dev/null 2>&1 || true
  echo "STOPPED: Rex couldn't load the new version, so the old one is back."; exit 1
fi
if [[ ! $own_config ]]; then echo "You changed $CONFIG/init.lua, so it stayed as it was. New actions are in $PROJECT/config/init.lua"; fi
if ! grep -qs 'rex __internal session-start' "$HOME/.claude/settings.json"; then
  echo "Claude chats won't come back after a Rex restart yet. To fix that: rex skill setup --agent claude"
fi
