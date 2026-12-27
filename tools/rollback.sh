#!/usr/bin/env bash
# Goes back to the Rex version from before switch.sh. Sessions and tabs stay, only the office closes.
# It ends every program in this account's Rex sessions.
source "$(dirname "$(readlink -f "$0")")/common.sh"
[[ -s $KEEP/last-backup ]] || die "there is no backup to go back to."
backup=$(<"$KEEP/last-backup"); was=$(<"$KEEP/old-version")
[[ -d $backup ]] || die "the backup $backup is missing."
if [[ ! ${PO_DETACHED:-} && ${1:-} != --force && $(field version || true) ]]; then
  idle || die "agents are busy. Wait for them, or use --force."
  [[ ${1:-} == --force ]] || returns || die "$CHATS"
fi
detach "$@"

if [[ $(field version || true) ]]; then
  wait_for_apps || die "Rex stayed open on a device. Quit it everywhere and run rollback.sh again."
fi
# After a failed switch, compare with what was there before it.
before=${PO_SESSIONS:-$(sessions 2>/dev/null || true)}; open_chats=${PO_CHATS:-$(chats 2>/dev/null || echo 0)}
say "Going back to Rex $was."
stop_and_hold || die "Rex didn't stay stopped. Quit it everywhere and run rollback.sh again."
# Remove only what switch.sh made.
rm -f "$DROPIN"; rmdir "$(dirname "$DROPIN")" 2>/dev/null || true
[[ $(readlink "$BIN/rex" || true) == "$NEW" ]] && rm "$BIN/rex"
[[ -L $CONFIG/pixel-office ]] && rm "$CONFIG/pixel-office"
if [[ -f $CONFIG/init.lua ]]; then
  if cmp -s "$CONFIG/init.lua" "$PROJECT/config/init.lua"; then rm "$CONFIG/init.lua"
  else mv "$CONFIG/init.lua" "$KEEP/init.lua.$(date +%s)"; say "Your changed init.lua is kept in $KEEP."; fi
fi
systemctl --user daemon-reload
# The old Rex reads the preview's data, so it stays. Putting back the older copy would make Rex apps
# ignore new tabs and show closed ones, because session version numbers would go down.
if ! start_as "$was" || [[ $before && $(sessions) != "$before" ]]; then
  say "Rex $was can't use the current data. Putting back the copy from before the switch."
  stop_and_hold || die "Rex didn't stay stopped. Quit it everywhere. The copy is in $backup."
  if [[ -d $STATE ]]; then mv "$STATE" "$KEEP/preview-state-$(date +%Y%m%d-%H%M%S)"; fi
  cp -a "$backup" "$STATE"
  start_as "$was" || die "Rex $was didn't start. Check: journalctl --user -u $UNIT"
  open_chats=0 # the copy can hold fewer chats
fi
catch_up "$was" "$open_chats" || die "Rex $was didn't start again. Check: journalctl --user -u $UNIT"
say "DONE: Rex $was, $(sessions) sessions."
