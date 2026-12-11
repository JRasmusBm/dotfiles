#!/bin/sh
#
# tests/notify-row.sh [BIN] — RAS-47: a multi-line `notify` writes one
# inbox row (RAS-117: even with LOCAL_CONFIG unset), and the readers (`notif`, `notif-depth`, `wt-cold --ping`)
# skip a line too short to be a row instead of crashing. RAS-134: a
# snoozed worktree's fyi is muted, its ask wakes it and lands. Nothing real
# is touched: LOCAL_CONFIG and the one board repo are a temp dir, and
# tmux, the toast and Linear are fakes first on PATH. BIN defaults to
# this checkout's bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/tnr.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
unset TMUX TMUX_PANE
export LOCAL_CONFIG="$_t/cfg" FAKE="$_t/fake"
mkdir -p "$LOCAL_CONFIG/worktrees" "$FAKE/bin"
for c in tmux hs osascript afplay focus-log lin wt-tell claude-pane; do
  printf '#!/bin/sh\necho "%s $*" >> "$FAKE/calls"\nexit 1\n' "$c" \
    > "$FAKE/bin/$c"
done
# gh: no PRs.
printf '#!/bin/sh\necho "[]"\n' > "$FAKE/bin/gh"
chmod +x "$FAKE/bin/"*
export PATH="$FAKE/bin:$_bin:$PATH"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath \
  GIT_CONFIG_VALUE_0=/dev/null
_inbox="$LOCAL_CONFIG/notifications"

_fail=0
ok() { echo "ok   $1"; }
no() { echo "FAIL $1"; _fail=1; }
check() { if eval "$2"; then ok "$1"; else no "$1"; fi; }

echo '# notify'
(cd "$_t" && NOTIFY_CLASS=stalled notify "P0	brief" "$(printf \
  'line one\n\n12\nline	three\n')")
check 'a multi-line message is one row' \
  'test "$(wc -l < "$_inbox")" -eq 1'
check 'with all nine fields' \
  'test "$(awk -F"\t" "{ print NF }" "$_inbox")" -eq 9'
check 'title tab became a space' 'test "$(cut -f3 "$_inbox")" = "P0 brief"'
check 'lines joined by a separator, blank ones dropped' \
  'test "$(cut -f4 "$_inbox")" = "line one · 12 · line three"'
NOTIFY_CLASS=stalled notify t 'plain' >/dev/null
check 'a one-line message is unchanged' \
  'test "$(sed -n 2p "$_inbox" | cut -f4)" = plain'

echo '# readers, on an inbox with the old split row'
: > "$_inbox"
printf '%s\tctx\tt\tline one\n12\n\nline three\t/p\t\t\tfyi\t\n' \
  "$(date +%s)" >> "$_inbox"
printf '%s\tother\tt\tm\t/q\t%%9\tsticky\tblocked\t\n' \
  "$(date +%s)" >> "$_inbox"
check 'notif count sees the one real row' \
  'test "$(notif count)" = "(1)  "'
check 'notif-depth runs' 'notif-depth --days 1 >/dev/null 2>"$_t/err"'
check 'notif-depth inbox() skips the short rows' \
  'test "$(python3 -c "
import importlib.machinery as m, importlib.util as u, sys
l = m.SourceFileLoader(\"d\", sys.argv[1]); s = u.spec_from_loader(\"d\", l)
d = u.module_from_spec(s); l.exec_module(d); print(len(d.inbox()))
" "$_bin/notif-depth")" = 1'

# RAS-117: a LaunchAgent without LOCAL_CONFIG (cswap-auto's pace ping)
# still lands in the inbox, at the one default.
(cd "$_t" && unset LOCAL_CONFIG && HOME="$_t/home" NOTIFY_CLASS=env \
  notify Tokens "Run out Tue")
check 'notify with LOCAL_CONFIG unset writes a row at the default' \
  'grep -q "Tokens" "$_t/home/.config/jrasmusbm/notifications"'
check 'every LaunchAgent sets LOCAL_CONFIG' \
  'test -z "$(grep -L LOCAL_CONFIG "$_root"/launchd/*.plist)"'

git init -q "$_t/app"
git -C "$_t/app" commit -q --allow-empty -m init
printf '# IN PROGRESS\n' > "$LOCAL_CONFIG/worktrees/app"
check 'wt-cold --ping survives' \
  'WT_SYNC_REPOS="$_t/app" wt-cold --ping >/dev/null 2>"$_t/err"'
check 'and writes its counts line' \
  'test "$(awk -F"\t" "{ print \$NF }" "$LOCAL_CONFIG/stalled.log")" = 1'
echo '# a snoozed worktree (RAS-134)'
git -C "$_t/app" worktree add -q -b s "$_t/app/.worktrees/s"
printf '# IN PROGRESS\n# SNOOZED\ns\n' > "$LOCAL_CONFIG/worktrees/app"
_snz="$LOCAL_CONFIG/worktrees/app.snoozed"
printf 's\ts\t2099-01-01T08:00\tIN PROGRESS\t%s\t%s\n' "$(date +%s)" \
  "$_t/app" > "$_snz"
: > "$_inbox"
(cd "$_t/app/.worktrees/s" && NOTIFY_CLASS=fyi notify t 'progress')
check 'its fyi is muted' \
  '! cat "$_inbox" "$_inbox.recent" 2>/dev/null | grep -q progress'
check 'and it stays snoozed' 'grep -q "^s	" "$_snz"'
(cd "$_t/app/.worktrees/s" && NOTIFY_CLASS=blocked notify t 'pick A or B?')
check 'its ask lands in the inbox' 'grep -q "pick A or B?" "$_inbox"'
check 'and wakes it' '! grep -q "^s	" "$_snz"'
check 'back in the section it came from' \
  'test "$(awk "/^# /{h=\$0} \$0==\"s\"{print h}" \
    "$LOCAL_CONFIG/worktrees/app")" = "# IN PROGRESS"'
check 'its agent is not told' '! grep -q "^wt-tell" "$FAKE/calls"'

echo '# a head child (RAS-182)'
for b in c h; do git -C "$_t/app" worktree add -q -b "$b" \
  "$_t/app/.worktrees/$b"; done
printf 'c\th\n' > "$LOCAL_CONFIG/worktrees/app.children"
_pings="$LOCAL_CONFIG/worktrees/app.pings"
: > "$_inbox"; : > "$FAKE/calls"
(cd "$_t/app/.worktrees/c" && NOTIFY_CLASS=blocked notify t 'which one?')
(cd "$_t/app/.worktrees/c" && NOTIFY_CLASS=blocked notify t 'this one?')
(cd "$_t/app/.worktrees/c" && NOTIFY_CLASS=fail notify t 'red')
check 'its pings are kept for head-status, newest per class' \
  'test "$(cut -f1,2,4,6 "$_pings" | tr "\t\n" ",;")" = \
   "c,h,blocked,this one?;c,h,fail,red;"'
check 'the head is not told' '! grep -q "^wt-tell" "$FAKE/calls"'
check 'and they stay out of my inbox' '! grep -q "one?\|red" "$_inbox"'
(cd "$_t/app/.worktrees/c" && NOTIFY_CLASS=fyi notify t 'done')
check 'an fyi is dropped' '! grep -q done "$_pings" "$_inbox"'
(cd "$_t/app/.worktrees/c" && NOTIFY_CLASS=env notify t 'VPN down')
check 'its env ping is mine' 'grep -q "VPN down" "$_inbox"'
rm -rf "$_t/app/.worktrees/h"
(cd "$_t/app/.worktrees/c" && NOTIFY_CLASS=blocked notify t 'gone?')
check 'head gone: its ask is mine' 'grep -q "gone?" "$_inbox"'

test "$_fail" = 0 || cat "$_t/err"
exit "$_fail"
