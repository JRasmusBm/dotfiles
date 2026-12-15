#!/bin/sh
#
# tests/wt-tunnel.sh [BIN] — a worktree whose session runs a `dev up
# --tunnel` stack (a shared pool lease) survives every automatic
# eviction: `wt rm`, `wt .`, `wt retire`, the merged sweep (`wt clean
# -f`); one without a tunnel still goes. LOCAL_CONFIG, the repo and
# its origin are a temp dir; tmux, pool, gh and the other neighbours
# are logging fakes first on PATH. BIN defaults to this checkout's
# bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/wtun.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
unset TMUX TMUX_PANE
export LOCAL_CONFIG="$_t/cfg" FAKE="$_t/fake"
mkdir -p "$LOCAL_CONFIG/worktrees" "$FAKE/bin"
for c in tmux notif notify tsp docker-slot wt-tell lin \
  tmux-session-name-from-path jrb-hook gh pool; do
  printf '#!/bin/sh\necho "%s $*" >> "$FAKE/calls"\n' "$c" \
    > "$FAKE/bin/$c"
  chmod +x "$FAKE/bin/$c"
done
echo 'exit 1' >> "$FAKE/bin/lin"
echo 'exit 1' >> "$FAKE/bin/wt-tell"
echo 'basename "$1"' >> "$FAKE/bin/tmux-session-name-from-path"
# pool held S shared: S is listed in $FAKE/shared.
echo 'test "$1 $3" = "held shared" && grep -qx "$2" "$FAKE/shared"' \
  >> "$FAKE/bin/pool"
# gh: every PR is merged.
echo 'case "$*" in *"pr view"*) echo MERGED ;; esac' >> "$FAKE/bin/gh"
export PATH="$FAKE/bin:$_bin:$PATH"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath \
  GIT_CONFIG_VALUE_0=/dev/null

_fail=0
ok() { echo "ok   $1"; }
no() { echo "FAIL $1"; _fail=1; }
check() { if eval "$2"; then ok "$1"; else no "$1"; fi; }

git init -q --bare "$_t/origin.git"
git clone -q "$_t/origin.git" "$_t/app" 2>/dev/null
_r="$_t/app"
git -C "$_r" commit -q --allow-empty -m init
git -C "$_r" push -q origin HEAD 2>/dev/null
for s in tun plain merged; do
  git -C "$_r" worktree add -q -b "fix/jrb/$s" "$_r/.worktrees/$s"
  git -C "$_r/.worktrees/$s" push -q origin "fix/jrb/$s" 2>/dev/null
done
echo tun > "$FAKE/shared"
_of="$LOCAL_CONFIG/worktrees/app"
printf '%s\n' '# IN PROGRESS' fix/jrb/tun fix/jrb/plain fix/jrb/merged \
  > "$_of"
_reg="$LOCAL_CONFIG/worktrees/app.registry"

kept() {
  test -d "$_r/.worktrees/tun" && ! grep -q '^tun	' "$_reg" 2>/dev/null \
    && ! grep -q 'kill-session -t =tun' "$FAKE/calls" 2>/dev/null
}

(cd "$_r" && wt rm fix/jrb/tun) 2>"$_t/err"
check 'wt rm: a tunneled stack stays, and says why' \
  'kept && grep -q "shared over a tunnel" "$_t/err"'

(cd "$_r/.worktrees/tun" && wt .) 2>/dev/null
check 'wt .: a tunneled stack stays' kept

(cd "$_r" && wt retire fix/jrb/tun Done) 2>/dev/null
check 'wt retire: a tunneled stack stays' kept

(cd "$_r" && wt clean -f) 2>/dev/null
check 'merged sweep: a tunneled stack stays' kept
check 'merged sweep: the others still go' \
  'grep -q "^plain	" "$_reg" && grep -q "^merged	" "$_reg"'

test "$_fail" = 0 && echo 'all ok'
exit "$_fail"
