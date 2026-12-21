#!/bin/sh
#
# tests/wt-rb-done.sh [BIN] — RAS-318: `wt rb --done` waits for the
# blocker to be done, not merged: its merge leaves the block, `wt
# done` or its ticket Done in Linear (`wt pr-gone`) lifts it, and a
# canceled blocker lifts any block with a tell that says canceled.
# Plain `wt rb` still lifts on merge. Nothing real is touched:
# LOCAL_CONFIG, the repo and its origin are a temp dir, and tmux,
# notif, Linear and the other neighbours are logging fakes first on
# PATH. BIN defaults to this checkout's bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/wrbd.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
unset TMUX TMUX_PANE CLAUDECODE
export LOCAL_CONFIG="$_t/cfg" FAKE="$_t/fake"
mkdir -p "$LOCAL_CONFIG/worktrees" "$FAKE/bin"
for c in tmux notif notify tsp docker-slot wt-tell lin flow-lead \
  tmux-session-name-from-path jrb-hook gh; do
  printf '#!/bin/sh\necho "%s $*" >> "$FAKE/calls"\n' "$c" \
    > "$FAKE/bin/$c"
  chmod +x "$FAKE/bin/$c"
done
# Undelivered tells land in wt-unblocked, where the test reads them.
echo 'exit 1' >> "$FAKE/bin/wt-tell"
echo 'basename "$1"' >> "$FAKE/bin/tmux-session-name-from-path"
# lin: `id BRANCH` is its abc-N; `status ID` reads $FAKE/status-ID.
cat >> "$FAKE/bin/lin" <<'EOF'
case "$1" in
  id) printf '%s' "${2##*/}" | sed -nE 's/^([a-z]+-[0-9]+).*/\1/p' \
    | tr a-z A-Z | grep . ;;
  status) cat "$FAKE/status-$2" 2>/dev/null ;;
  state|block) ;;
  *) exit 1 ;;
esac
EOF
export PATH="$FAKE/bin:$_bin:$PATH"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath \
  GIT_CONFIG_VALUE_0=/dev/null

_fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; _fail=1
  fi; }

git init -q --bare "$_t/origin.git"
git clone -q "$_t/origin.git" "$_t/app" 2>/dev/null
_r="$_t/app"
git -C "$_r" commit -q --allow-empty -m init
git -C "$_r" push -q origin HEAD 2>/dev/null
for s in abc-1-dep abc-2-blk abc-3-plain abc-4-solo; do
  git -C "$_r" worktree add -q -b "fix/jrb/$s" "$_r/.worktrees/$s"
done
_of="$LOCAL_CONFIG/worktrees/app"
_bf="$_of.blocked"
_ub="$LOCAL_CONFIG/wt-unblocked"
printf '%s\n' '# IN PROGRESS' fix/jrb/abc-1-dep fix/jrb/abc-2-blk \
  fix/jrb/abc-3-plain fix/jrb/abc-4-solo > "$_of"

in_wt() { _s="$1"; shift; (cd "$_r/.worktrees/$_s" && wt "$@") \
  2>>"$_t/err"; }
in_main() { (cd "$_r" && wt "$@") 2>>"$_t/err"; }
blocked() { grep -q "^$1	" "$_bf"; }
told() { grep -q "^$_r/.worktrees/$1	.*$2" "$_ub" 2>/dev/null; }

echo '# rb --done on a worktree: merged keeps it, done lifts it'
in_wt abc-1-dep rb --done abc-2-blk
check 'row says done and the blocker ticket' \
  'grep -qx "abc-1-dep	fix/jrb/abc-1-dep	abc-2-blk		done ABC-2" "$_bf"'
in_wt abc-3-plain rb abc-2-blk
check 'plain rb keeps its 3-column row' \
  'grep -qx "abc-3-plain	fix/jrb/abc-3-plain	abc-2-blk" "$_bf"'
in_main settle fix/jrb/abc-2-blk 'PROD REVIEW'
check 'merge lifts the plain block' '! blocked abc-3-plain'
check 'and tells it merged' 'told abc-3-plain "abc-2-blk merged"'
check 'merge keeps the --done block' 'blocked abc-1-dep'
check 'and tells it nothing' '! told abc-1-dep .'
echo 'started	Needs live verification' > "$FAKE/status-ABC-2"
in_main pr-gone
check 'Linear not done yet: still blocked' 'blocked abc-1-dep'
in_main retire fix/jrb/abc-2-blk Done
check 'blocker done: lifted' '! blocked abc-1-dep'
check 'tell says done' 'told abc-1-dep "abc-2-blk is done"'

echo '# rb --done on a ticket with no worktree: Linear lifts it'
: > "$_ub"
in_wt abc-1-dep rb --done ABC-9
check 'blocker is the ticket' \
  'grep -qx "abc-1-dep	fix/jrb/abc-1-dep	ABC-9		done ABC-9" "$_bf"'
check 'preview says until done' \
  'wt-preview "$_r" abc-1-dep 2>/dev/null | grep -q "blocked by  ABC-9 (until done"'
echo 'started	Owner review' > "$FAKE/status-ABC-9"
in_main pr-gone
check 'open ticket: still blocked' 'blocked abc-1-dep'
echo 'completed	Done' > "$FAKE/status-ABC-9"
in_main pr-gone
check 'ticket Done: lifted' '! blocked abc-1-dep'
check 'tell says done in Linear' \
  'told abc-1-dep "ABC-9 is done (Linear: Done)"'
in_wt abc-4-solo rb --done 'no ticket here'
check 'rb --done on free text is refused' '! blocked abc-4-solo'

echo '# a canceled blocker wakes plain and --done waiters, saying so'
: > "$_ub"
in_wt abc-1-dep rb --done abc-4-solo
in_wt abc-3-plain rb abc-4-solo
echo 'canceled	Canceled' > "$FAKE/status-ABC-4"
in_main pr-gone
check 'canceled in Linear: both lifted' \
  '! blocked abc-1-dep && ! blocked abc-3-plain'
check 'the tell says canceled and to rethink' \
  'told abc-1-dep "abc-4-solo (ABC-4) was canceled.*rethink"'
: > "$_ub"
in_wt abc-1-dep rb --done abc-4-solo
in_main pr-gone
check 'once per state: a re-block stays' 'blocked abc-1-dep'
in_main retire fix/jrb/abc-4-solo Canceled
check 'wt cancel lifts it, saying canceled' \
  '! blocked abc-1-dep && told abc-1-dep "abc-4-solo was canceled"'

exit "$_fail"
