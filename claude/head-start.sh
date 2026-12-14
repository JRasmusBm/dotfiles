#!/bin/sh
# SessionStart hook (startup, resume, clear, compact): a session in a
# head branch's worktree (one listed in $LOCAL_CONFIG/worktrees/
# <repo>.heads, as `wt head` writes it) learns it is on a head before
# its first step: load the head-branch skill, take state from
# head-status. It gets the head-status overview with it: the M-w cache
# head-status-sync writes every minute, with its age, or a live run
# (8s at most) when there is none. A session in a head's child
# (<repo>.children) is told to run the head-child skill, where the
# head's rules for it live (RAS-195). Elsewhere it prints nothing.
cwd=$(jq -r '.cwd // empty' 2>/dev/null)
top=$(git -C "${cwd:-.}" rev-parse --show-toplevel 2>/dev/null) || exit 0
case "$top" in */.worktrees/*) ;; *) exit 0 ;; esac
slug=$(basename "$top")
repo=$(basename "${top%/.worktrees/*}")
conf="${LOCAL_CONFIG:-$HOME/.config/jrasmusbm}"
if ! grep -qxF "$slug" "$conf/worktrees/$repo.heads" 2>/dev/null; then
  head=$(awk -F '\t' -v s="$slug" '$1 == s { h = $2 } END { print h }' \
    "$conf/worktrees/$repo.children" 2>/dev/null)
  test -n "$head" && grep -qxF "$head" "$conf/worktrees/$repo.heads" \
    2>/dev/null || exit 0
  echo "This worktree is head branch $head's child: run the head-child" \
    "skill before your next step, its rules are yours."
  exit 0
fi

echo "This worktree is a head branch: load the head-branch skill; state" \
  "comes from head-status, never the ledger or git log."
cache="${XDG_CACHE_HOME:-$HOME/.cache}/head-status/$repo/$slug"
if test -s "$cache"; then
  echo "head-status overview, $(( ($(date +%s) - $(stat -f %m "$cache")) \
    / 60 ))m old (head-status-sync, every minute):"
  awk '/^## /{exit} 1' "$cache"
else
  echo "head-status overview (live):"
  (cd "$top" && gtimeout 8 head-status 2>&1) || echo "(head-status gave up)"
fi | head -c 9000
exit 0
