#!/bin/sh
#
# tests/wt-tell-head-report.sh [BIN] — a head's child telling its head
# takes no turn there: wt-tell keeps it as a report row in <repo>.pings
# (newest per child) for head-status, a hand relay's `-` key too.
# WT_TELL_TURN=1 and anyone not that head's child still tell.
# WT_TELL_NO_REVIVE makes a tell that passes fail fast at the ping
# (notify, a logging fake); LOCAL_CONFIG and TMUX_TMPDIR are a temp
# dir. BIN defaults to this checkout's bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d /tmp/wth.XXXX)" && pwd -P)"
unset TMUX TMUX_PANE WT_TELL_SID WT_TELL_TURN RUN_SLOT_PENDING \
  RUN_SLOT_ID CLAUDE_CODE_SESSION_ID
export TMUX_TMPDIR="$_t/s" LOCAL_CONFIG="$_t/cfg" \
  CLAUDE_CONFIG_DIR="$_t/cc" FAKE="$_t/fake" WT_TELL_NO_REVIVE=1
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
mkdir -p "$TMUX_TMPDIR" "$LOCAL_CONFIG/worktrees" "$FAKE"
export PATH="$FAKE:$_bin:$PATH"
_fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; _fail=1; fi; }
printf '#!/bin/sh\necho "$*" >> "$FAKE/pinged"\n' > "$FAKE/notify"
chmod +x "$FAKE/notify"

_r="$_t/repo"
mkdir -p "$_r/.worktrees/h" "$_r/.worktrees/c/sub" "$_r/.worktrees/o"
_cf="$LOCAL_CONFIG/worktrees/repo"
echo h > "$_cf.heads"
printf 'c\th\n' > "$_cf.children"
reset() { rm -f "$FAKE/pinged" "$_cf.pings" "$LOCAL_CONFIG/wt-told"; }
# $1 the sender's dir under .worktrees, then wt-tell's args.
from() { _d="$1"; shift; ( cd "$_r/.worktrees/$_d" && wt-tell "$@" ) \
  2> "$_t/err"; }

echo "# the head's child: a report row, no tell"
reset
from c/sub "$_r/.worktrees/h" k1 'green' 'try it at /x'
check 'exit 0' 'test $? = 0'
check 'one report row, the child and head named' \
  'test "$(cut -f1,2,4,5,6 "$_cf.pings")" = "$(printf \
   "c\th\treport\tgreen\ttry it at /x")"'
check 'nothing delivered or pinged' '! test -e "$FAKE/pinged"'
check 'the sender learns where it went' 'grep -q head-status "$_t/err"'
from c "$_r/.worktrees/h" k2 'ask' "$(printf 'two\tlines\nhere')"
check 'the newest replaces it, flattened' \
  'test "$(wc -l < "$_cf.pings")" -eq 1 &&
   test "$(cut -f5,6 "$_cf.pings")" = "$(printf "ask\ttwo lines here")"'
from c "$_r/.worktrees/h" - - 'relayed'
check 'a hand key (-): a report too, nothing told' \
  'test "$(wc -l < "$_cf.pings")" -eq 1 &&
   test "$(cut -f6 "$_cf.pings")" = relayed && ! test -e "$FAKE/pinged"'

for _c in "WT_TELL_TURN=1|c|k3" "not its child|o|k4"; do
  _n="${_c%%|*}" _x="${_c#*|}"; _s="${_x%%|*}" _k="${_x#*|}"
  echo "# $_n: told as before"
  reset
  if test "$_n" = WT_TELL_TURN=1; then export WT_TELL_TURN=1; fi
  from "$_s" "$_r/.worktrees/h" "$_k" 'p' 'q'
  unset WT_TELL_TURN
  check "$_n: no report row" '! test -s "$_cf.pings"'
  check "$_n: a tell (no chat there: pinged)" 'test -s "$FAKE/pinged"'
done

echo "# the child telling another worktree: told as before"
reset
from c "$_r/.worktrees/o" k5 'p' 'q'
check 'no report row' '! test -s "$_cf.pings"'
check 'a tell' 'test -s "$FAKE/pinged"'

exit "$_fail"
