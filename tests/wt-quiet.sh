#!/bin/sh
#
# tests/wt-quiet.sh — scenarios for bin/wt-quiet (`wt quiet`): rules
# and their precedence, held tells (order, one per key, the newest
# status update), held starts, delivery on `off`, per scope, and
# `send` by category. Then
# the real wt-tell against a quiet worktree. tmux, wt-tell (for the
# delivery checks), run-slot and tmux-session-name-from-path are
# logging fakes; LOCAL_CONFIG is a temp dir. Nothing real is touched.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/wq.XXXX)"
unset TMUX TMUX_PANE WT_TELL_SID WT_TELL_TURN WT_TELL_FROM
export LOCAL_CONFIG="$_t/cfg" HOME="$_t/home" FAKE="$_t/fake" \
  SHELL=/bin/sh ENV= GIT_CONFIG_NOSYSTEM=1
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
mkdir -p "$LOCAL_CONFIG/worktrees" "$FAKE/bin" "$HOME"
export PATH="$FAKE/bin:$_root/bin:$PATH"
printf '#!/bin/sh\necho "run-slot $*" >> "$FAKE/log"\n' > "$FAKE/bin/run-slot"
printf '#!/bin/sh\necho "wt-tell $* send=${WT_QUIET_SEND:-}" >> "$FAKE/log"\n' \
  > "$FAKE/bin/wt-tell"
cat > "$FAKE/bin/tmux" <<'X'
#!/bin/sh
echo "tmux $*" >> "$FAKE/log"
case "$1" in
  new-window) echo %9 ;;
  display-message) test "$4" = '=x-11:' && echo "$R/.worktrees/x-11" ;;
esac
X
printf '#!/bin/sh\nbasename "$1" | tr . _\n' \
  > "$FAKE/bin/tmux-session-name-from-path"
chmod +x "$FAKE/bin/"*

_pass=0 _fail=0
_ok() { _pass=$((_pass + 1)); echo "ok   $1"; }
_no() { _fail=$((_fail + 1)); echo "FAIL $1"; }
_check() { if eval "$2"; then _ok "$1"; else _no "$1"; fi; }
_q() { wt-quiet ok "$1" && echo loud || echo quiet; }

export R="$_t/r" O="$_t/other"
mkdir -p "$R/.worktrees/x-10" "$R/.worktrees/x-11" "$R/.worktrees/ras-7-y" \
  "$O"

_check "no rules: loud everywhere" \
  'test "$(_q "$R/.worktrees/x-10")$(_q "$O")" = loudloud'
_check "show: default loud" 'test "$(wt-quiet)" = "default	loud"'

wt-quiet on > /dev/null
_check "on: the default is quiet, everywhere" \
  'test "$(_q "$R/.worktrees/x-10")$(_q "$R")$(_q "$O")" = quietquietquiet'
wt-quiet off r > /dev/null
_check "a repo's override: its worktrees and main checkout loud" \
  'test "$(_q "$R/.worktrees/x-10")$(_q "$R")$(_q "$O")" = loudloudquiet'
wt-quiet on x-10 > /dev/null
_check "a worktree's override beats its repo's" \
  'test "$(_q "$R/.worktrees/x-10")$(_q "$R/.worktrees/x-11")" = quietloud'
wt-quiet on RAS-7 > /dev/null
_check "a ticket id is its worktree" \
  'test "$(_q "$R/.worktrees/ras-7-y")" = quiet'
_check "a session name resolves through tmux" \
  'test "$(_q x-11)" = loud'
(cd "$R/.worktrees/x-11" && wt-quiet on . > /dev/null)
_check ". is this worktree" 'test "$(_q "$R/.worktrees/x-11")" = quiet'
wt-quiet on > /dev/null
_check "on with no scope keeps the overrides" \
  'test "$(wt-quiet | head -2 | tr "\t\n" " /")" = "default quiet/loud r/"'
_check "badge: quiet in red" \
  'wt-quiet badge "$O" | grep -q "#\[fg=red\]quiet"'
_check "badge: nothing where it is loud" \
  'test -z "$(wt-quiet badge "$R")"'

# Held tells: order, one per key, the newest status update.
_x10="$R/.worktrees/x-10"
wt-quiet hold "$_x10" ci:5 "ci red" "CI failed" %1 > "$_t/out"
_check "hold says it is held" 'grep -q "^held: x-10 is quiet" "$_t/out"'
wt-quiet hold "$_x10" cr:5:1 "review" "a review" > /dev/null
wt-quiet hold "$_x10" ci:5 "ci green" "CI passed" > /dev/null
wt-quiet hold "$_x10" cr:5:1 "review again" "same key" > /dev/null
WT_TELL_SID=s1 wt-quiet hold "$O" w8:o:1 "w8 due" "wake" > /dev/null
wt-quiet hold "$O" w8:o:1 "w8 due" "wake" > /dev/null
_check "held: one per key, a status key only its newest, in order" \
  'test "$(wt-quiet held | cut -f2,4 | tr "\t\n" " /")" = \
"x-10 cr:5:1/x-10 ci:5/other w8:o:1/"'
_check "a key held keeps its first text" \
  'grep "cr:5:1" "$LOCAL_CONFIG/quiet.held" | grep -q "\"a review\""'
_check "the status key keeps its newest text" \
  'grep "ci:5" "$LOCAL_CONFIG/quiet.held" | grep -q "CI passed"'
_check "show counts what is held" 'wt-quiet | grep -qx "held	3"'

# A held start (an inbox watcher's new chat).
: > "$FAKE/log"
wt-quiet start "$O" slack "claude hi" > "$_t/out"
_check "start where quiet: held, no window" \
  'grep -q "^held" "$_t/out" && ! grep -q new-window "$FAKE/log"'
wt-quiet start "$R" slack "claude yo" > "$_t/out"
_check "start where loud: a window, the line typed" \
  'grep -q "new-window.*-n slack" "$FAKE/log" \
   && grep -q "send-keys -t %9 claude yo Enter" "$FAKE/log"'

# Delivery on off, per scope.
: > "$FAKE/log"
wt-quiet off x-10 > "$_t/out"
_check "off x-10: its tells told in order, the rest still held" \
  'test "$(grep "^wt-tell" "$FAKE/log" | cut -d" " -f3 | tr "\n" " ")" \
= "cr:5:1 ci:5 " && test "$(wt-quiet held | cut -f2 | sort -u | tr "\n" " ")" \
= "other "'
_check "off pumps run-slot" 'grep -q "^run-slot pump" "$FAKE/log"'
: > "$FAKE/log"
wt-quiet off > "$_t/out"
_check "off (default): the w8 told, the start run" \
  'grep -q "^wt-tell $O w8:o:1 w8 due wake" "$FAKE/log" \
   && grep -q "send-keys -t %9 claude hi Enter" "$FAKE/log"'
_check "nothing held after" 'test ! -e "$LOCAL_CONFIG/quiet.held"'
wt-quiet off r > /dev/null
_check "a loud default needs no line" \
  'test "$(wt-quiet | head -1)" = "default	loud"'

# send: by category, the rules untouched.
wt-quiet on > /dev/null
_x11="$R/.worktrees/x-11"
wt-quiet hold "$_x10" shipp:1 "ship" "ship it" > /dev/null
wt-quiet hold "$_x10" awake:1 "awake" "wake" > /dev/null
wt-quiet hold "$_x11" shipp:2 "ship" "ship it" > /dev/null
wt-quiet hold "$O" w8:o:2 "w8 due" "wake" > /dev/null
wt-quiet hold "$O" w8over:o:3 "w8 over" "late" > /dev/null
wt-quiet start "$O" slack "claude hey" > /dev/null
_check "held -c: count per category, most first" \
  'test "$(wt-quiet held -c | head -1)" = "2	shipp" \
   && wt-quiet held -c | grep -qx "1	start"'
: > "$FAKE/log"
wt-quiet send shipp x-11 > "$_t/out"
_check "send CAT SCOPE: only that worktree's" \
  'test "$(grep "^wt-tell" "$FAKE/log" | cut -d" " -f2,3)" = "$_x11 shipp:2" \
   && grep -q "^told	x-11	shipp:2" "$_t/out"'
_check "send: the tell carries WT_QUIET_SEND" \
  'grep -q "^wt-tell .* send=1" "$FAKE/log"'
: > "$FAKE/log"
wt-quiet send 'w8,sh*,start' > /dev/null
_check "send CAT,glob: every scope, oldest first, starts forced" \
  'test "$(grep "^wt-tell" "$FAKE/log" | cut -d" " -f3 | tr "\n" " ")" \
= "shipp:1 w8:o:2 " && grep -q "send-keys -t %9 claude hey Enter" "$FAKE/log"'
_check "send: the rest still held, still quiet" \
  'test "$(wt-quiet held | cut -f4 | tr "\n" " ")" = "awake:1 w8over:o:3 " \
   && test "$(_q "$_x11")" = quiet && test "$(wt-quiet | head -1)" = \
"default	quiet"'
_check "send with no CAT: usage" '! wt-quiet send 2>/dev/null'
wt-quiet off > /dev/null

# The real wt-tell: a quiet worktree's tell is held, not sent.
rm -f "$FAKE/bin/wt-tell"
git init -q -b main "$_t/g"
git -C "$_t/g" -c user.name=t -c user.email=t@t commit -q --allow-empty -m 0
git -C "$_t/g" worktree add -q -b x-20 "$_t/g/.worktrees/x-20" 2>/dev/null
wt-quiet on x-20 > /dev/null
: > "$FAKE/log"
(cd "$_t/g" && wt-tell "$_t/g/.worktrees/x-20" ci:9 "ci red" "fix CI") \
  > "$_t/out" 2>&1
_check "wt-tell to a quiet worktree: held, nothing typed" \
  'grep -q "^held: x-20" "$_t/out" && ! grep -q send-keys "$FAKE/log" \
   && wt-quiet held | grep -q "x-20	tell	ci:9"'
(cd "$_t/g" && WT_QUIET_SEND=1 wt-tell "$_t/g/.worktrees/x-20" ci:10 \
  "ci red" "fix CI") > "$_t/out" 2>&1
_check "wt-tell with WT_QUIET_SEND: not held" \
  '! grep -q "^held" "$_t/out" && ! wt-quiet held | grep -q "ci:10"'

echo "$_pass passed, $_fail failed"
test "$_fail" = 0
