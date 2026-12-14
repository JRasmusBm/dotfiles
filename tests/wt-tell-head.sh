#!/bin/sh
#
# tests/wt-tell-head.sh [BIN] — a head (<repo>.heads) takes no tells:
# wt-tell prints `not sent` naming the restack and exits 0, from its
# child, any other unit and a hand relay's `-` key alike; its own w8
# keys still go through. Other worktrees are told as before.
# WT_TELL_NO_REVIVE makes a tell that passes fail fast at the ping
# (notify, a logging fake); LOCAL_CONFIG and TMUX_TMPDIR are a temp
# dir. BIN defaults to this checkout's bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d /tmp/wth.XXXX)" && pwd -P)"
unset TMUX TMUX_PANE WT_TELL_SID RUN_SLOT_PENDING RUN_SLOT_ID \
  CLAUDE_CODE_SESSION_ID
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
reset() { rm -f "$FAKE/pinged" "$LOCAL_CONFIG/wt-told"; }
from() { _d="$1"; shift; ( cd "$_r/.worktrees/$_d" && wt-tell "$@" ) \
  2> "$_t/err"; }

for _c in c/sub:k1 o:k2 c:-; do
  reset
  from "${_c%%:*}" "$_r/.worktrees/h" "${_c#*:}" 'green' 'try it'
  check "from $_c: exit 0, not sent, names the restack" \
    'test $? = 0 && grep -q "^not sent: h is a head.*restack" "$_t/err"'
  check "from $_c: nothing delivered or pinged" '! test -e "$FAKE/pinged"'
done
test "$(grep -c . "$_t/err")" = 1 || { echo "FAIL one line"; _fail=1; }

reset
from c "$_r/.worktrees/o" k5 'p' 'q'
check 'the child telling another worktree: a tell' 'test -s "$FAKE/pinged"'

exit "$_fail"
