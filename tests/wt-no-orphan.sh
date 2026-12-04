#!/bin/sh
#
# tests/wt-no-orphan.sh [BIN] — an agent's `wt add|fix|feat <free
# text>` makes a worktree with no ticket and no kickoff agent: wt
# refuses it before anything is made (RAS-150; `wt add` since
# before). A ticket (URL, or an id for add) passes the guard: run in
# an empty dir that is no repo, so it fails right after, making
# nothing. LOCAL_CONFIG is a temp dir. BIN defaults to this
# checkout's bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/wtno.XXXX)"
trap 'rm -rf "$_t"' EXIT
export LOCAL_CONFIG="$_t/cfg" CLAUDECODE=1
unset WT_ALLOW_ADD
mkdir -p "$LOCAL_CONFIG/worktrees" "$_t/d"
_fail=0
ok() { echo "ok   $1"; }
no() { echo "FAIL $1"; _fail=1; }
# run CMD ARG: refused iff stderr has the refusal and it exits 1.
refused() {
  ( cd "$_t/d" && "$_bin/wt" "$1" "$2" ) >/dev/null 2>"$_t/err" </dev/null
  test $? = 1 && grep -q "agents don't run 'wt $1' with free text" \
    "$_t/err"
}
_url=https://linear.app/x/issue/RAS-1/some-fix
_proj=https://linear.app/x/project/some-proj-0123456789ab

for c in fix feat add; do
  if refused "$c" "tidy the thing"; then ok "agent: wt $c <text> refused"
  else no "agent: wt $c <text> refused"; fi
done
for c in fix feat; do
  for a in "$_url" "$_proj"; do
    if refused "$c" "$a"; then no "agent: wt $c $a passes"
    else ok "agent: wt $c $a passes"; fi
  done
done
if refused add ras-1-some-fix; then no "agent: wt add <ticket id> passes"
else ok "agent: wt add <ticket id> passes"; fi
if WT_ALLOW_ADD=1 refused fix "tidy"; then no "WT_ALLOW_ADD lets it"
else ok "WT_ALLOW_ADD lets it"; fi
if CLAUDECODE= refused fix "tidy"; then no "me (no CLAUDECODE): passes"
else ok "me (no CLAUDECODE): passes"; fi
test -z "$(ls -A "$_t/d")" && ok "nothing made" || no "nothing made"
exit "$_fail"
