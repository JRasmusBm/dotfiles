#!/bin/sh
#
# tests/wt-stall.sh [BIN] — RAS-226: `wt stall <branch> <slug> [back]`
# (wt ls --stall) moves an IN PROGRESS row to # STALLED and back, only
# from that section; a P0 row changes its origin in <board>.p0; Linear
# is left alone. `wt done` drops the row's P0 origin. Temp repo and
# LOCAL_CONFIG; tmux, Linear and the other neighbours are logging fakes.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/wstall.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
unset TMUX TMUX_PANE CLAUDECODE
export LOCAL_CONFIG="$_t/cfg" FAKE="$_t/fake"
mkdir -p "$LOCAL_CONFIG/worktrees" "$FAKE/bin"
for c in tmux notif notify tsp docker-slot wt-tell lin \
  tmux-session-name-from-path jrb-hook gh; do
  printf '#!/bin/sh\necho "%s $*" >> "$FAKE/calls"\n' "$c" \
    > "$FAKE/bin/$c"
  chmod +x "$FAKE/bin/$c"
done
echo 'basename "$1"' >> "$FAKE/bin/tmux-session-name-from-path"
export PATH="$FAKE/bin:$_bin:$PATH"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath \
  GIT_CONFIG_VALUE_0=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t \
  GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

_fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; _fail=1; fi; }

_r="$_t/app"
git init -q -b main "$_r"
git -C "$_r" commit -q --allow-empty -m init
for s in x y p q; do
  git -C "$_r" worktree add -q -b "fix/jrb/$s" "$_r/.worktrees/$s"
done
_of="$LOCAL_CONFIG/worktrees/app"
printf '%s\n' '# P0' fix/jrb/p fix/jrb/q '# IN PROGRESS' fix/jrb/x \
  '# OWNER REVIEW' fix/jrb/y > "$_of"
printf 'fix/jrb/q\tIN PROGRESS\n' > "$_of.p0"
insec() { awk -v s="# $1" -v r="$2" '/^# /{c=$0} $0==r{f=(c==s)}
  END{exit !f}' "$_of"; }
st() { (cd "$_r" && wt stall "$@") 2>>"$_t/err"; }

st fix/jrb/x x
check "an IN PROGRESS row goes to # STALLED, Linear untouched" \
  'insec STALLED fix/jrb/x && ! grep -q "^lin" "$FAKE/calls" 2>/dev/null'
check "STALLED sits right after IN PROGRESS" \
  'test "$(grep "^# " "$_of" | sed -n 3p)" = "# STALLED"'
st fix/jrb/y y
check "a row in another section stays" 'insec "OWNER REVIEW" fix/jrb/y'
st fix/jrb/x x back
check "back: a STALLED row returns to # IN PROGRESS" \
  'insec "IN PROGRESS" fix/jrb/x'
st fix/jrb/y y back
check "back: only from # STALLED" 'insec "OWNER REVIEW" fix/jrb/y'

st fix/jrb/p p
st fix/jrb/q q
check "a P0 row stays in # P0, its origin becomes STALLED" \
  'insec P0 fix/jrb/p && insec P0 fix/jrb/q \
    && grep -qx "fix/jrb/p	STALLED" "$_of.p0" \
    && grep -qx "fix/jrb/q	STALLED" "$_of.p0"'
st fix/jrb/q q back
check "back: a P0 row's origin returns to IN PROGRESS" \
  'grep -qx "fix/jrb/q	IN PROGRESS" "$_of.p0" \
    && grep -qx "fix/jrb/p	STALLED" "$_of.p0"'

(cd "$_r/.worktrees/q" && wt done) >/dev/null 2>>"$_t/err"
check "wt done drops the row's P0 origin with it" \
  '! grep -q "fix/jrb/q" "$_of" "$_of.p0"'

test "$_fail" = 0 && echo "all passed" || { cat "$_t/err"; exit 1; }
