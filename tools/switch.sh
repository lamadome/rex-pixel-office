#!/usr/bin/env bash
# Moves this account's Rex server to the preview and installs Pixel Office.
# It ends every program in this account's Rex sessions. usage: switch.sh [--force]
source "$(dirname "$(readlink -f "$0")")/common.sh"

if [[ ! ${PO_DETACHED:-} ]]; then
  [[ -x $NEW ]] || die "Rex $VERSION isn't in $NEW."
  [[ -e $DROPIN ]] && die "already switched. Run rollback.sh first."
  [[ -e $CONFIG/init.lua || -L $CONFIG/init.lua || -e $CONFIG/pixel-office ]] && die "$CONFIG already has a configuration. Add the lines from config/init.lua by hand."
  [[ -e $BIN/rex || -L $BIN/rex ]] && die "$BIN/rex already exists."
  [[ $(field version) ]] || die "Rex isn't running."
  [[ ${1:-} == --force ]] || idle || die "agents are busy. Wait for them, or use --force."
  [[ ${1:-} == --force ]] || returns || die "$CHATS"
fi
detach "$@"

wait_for_apps || die "Rex stayed open on a device. Nothing was changed."
[[ ${1:-} == --force ]] || idle || die "an agent started working again. Nothing was changed."
before=$(sessions); open_chats=$(chats); was=$(field version)
backup=$KEEP/backup-$(date +%Y%m%d-%H%M%S)
say "Rex $was, $before sessions. Stopping it."
stop_and_hold || die "Rex $was didn't stay stopped. Nothing was changed."
cp -a "$STATE" "$backup"
echo "$backup" >"$KEEP/last-backup"
echo "$was" >"$KEEP/old-version"
mkdir -p "$(dirname "$DROPIN")" "$CONFIG" "$BIN"
printf '[Service]\nExecStart=\nExecStart=%s server run --log-format text%s\n' "$NEW" "${ARGS:+ $ARGS}" >"$DROPIN"
ln -s "$NEW" "$BIN/rex"
ln -s "$PROJECT" "$CONFIG/pixel-office"
cp "$PROJECT/config/init.lua" "$CONFIG/init.lua"
systemctl --user daemon-reload

good() {
  start_as "$VERSION" || { say "The preview didn't start."; return 1; }
  [[ $(sessions) == "$before" ]] || { say "Expected $before sessions, found $(sessions)."; return 1; }
  for _ in $(seq 40); do
    if ask "$NEW" server status | grep -q 'pixel-office: running'; then catch_up "$VERSION" "$open_chats"; return; fi
    sleep 0.25
  done
  say "The plugin didn't start."; return 1
}
if good; then
  say "DONE: Rex $VERSION, $before sessions, Pixel Office is running. Backup: $backup"
else
  say "Going back to Rex $was."
  PO_SESSIONS=$before PO_CHATS=$open_chats exec /bin/bash "$PROJECT/tools/rollback.sh"
fi
