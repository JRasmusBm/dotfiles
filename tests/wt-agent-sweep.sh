#!/bin/sh
#
# tests/wt-agent-sweep.sh [BIN] — RAS-207: `wt clean --agents` sweeps
# a chat-less Claude worktree (.claude/worktrees/*, any name) whose
# work is safe elsewhere, one printed line each: clean
# and pushed (head pinned in refs/wt first, dir moved aside) or
# squash-merged into origin/main, or idle over a day (RAS-210): its
# tip and work in progress kept under refs/agent-sweep/<id>, an
# unpushed branch kept. Keeps a recently touched unpushed one and
# dirty one (no chat: a subagent has none of its own), one a live
# process has as cwd and one a live pid has locked, however old;
# deletes one whose dir is gone outright, whatever its lock says.
# `-n` first lists the same removals and changes nothing.
# Everything runs in a temp dir. BIN defaults to this checkout's bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d /tmp/wags.XXXX)" && pwd -P)"
_pids=""
trap 'kill $_pids 2>/dev/null; test -n "${KEEP:-}" || rm -rf "$_t"' EXIT
unset TMUX TMUX_PANE
export LOCAL_CONFIG="$_t/cfg" FAKE="$_t/fake"
mkdir -p "$LOCAL_CONFIG/worktrees" "$FAKE/bin"
for c in tmux notif notify tsp jrb-hook gh lin; do
  printf '#!/bin/sh\nexit 1\n' > "$FAKE/bin/$c"
  chmod +x "$FAKE/bin/$c"
done
export PATH="$FAKE/bin:$_bin:$PATH"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath \
  GIT_CONFIG_VALUE_0=/dev/null

_fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"
  _fail=1; fi; }

_r="$_t/app"
git init -q -b main "$_r"
git -C "$_r" commit -q --allow-empty -m init
git init -q --bare "$_t/origin.git"
git -C "$_r" remote add origin "$_t/origin.git"
git -C "$_r" push -q origin main
git -C "$_r" remote set-head origin main
_old="$(($(date +%s) - 2 * 86400))"
_oldt="$(date -r "$_old" +%Y%m%d%H%M)"
# Idle two days: worktree added, committed and edited back then.
for a in stale oldcwd newfile nested; do
  _p="$_r/.claude/worktrees/agent-$a"
  GIT_COMMITTER_DATE="@$_old" git -C "$_r" worktree add -q \
    -b "worktree-agent-$a" "$_p"
  echo "$a" > "$_p/$a"
  git -C "$_p" add "$a"
  GIT_COMMITTER_DATE="@$_old" git -C "$_p" commit -q -m "$a"
done
_w="$_r/.claude/worktrees"
echo edited >> "$_w/agent-stale/stale"
echo new > "$_w/agent-stale/untracked"
# newfile: works only in a new dir, its file touched just now.
mkdir -p "$_w/agent-newfile/newdir/sub"
echo now > "$_w/agent-newfile/newdir/sub/f"
# nested: a repo cloned inside it, its work untracked by the outer.
git init -q "$_w/agent-nested/emb"
echo u > "$_w/agent-nested/emb/u"
touch -t "$_oldt" "$_w/agent-stale/stale" "$_w/agent-stale/untracked" \
  "$_w/agent-newfile/newdir" "$_w/agent-nested/emb"
for a in stale oldcwd newfile nested; do
  touch -t "$_oldt" "$_r/.git/worktrees/agent-$a/index" \
    "$_r/.git/worktrees/agent-$a/logs/HEAD"
done
_stale_sha="$(git -C "$_w/agent-stale" rev-parse HEAD)"
for a in pushed squashed unpushed dirty cwd locked; do
  _p="$_r/.claude/worktrees/agent-$a"
  git -C "$_r" worktree add -q -b "worktree-agent-$a" "$_p"
  echo "$a" > "$_p/$a"
  git -C "$_p" add "$a"
  git -C "$_p" commit -q -m "$a"
done
for a in pushed cwd locked; do
  git -C "$_r" push -q origin "worktree-agent-$a"
done
# Named by the harness without the agent- prefix.
git -C "$_r" worktree add -q -b iso-branch "$_r/.claude/worktrees/iso-x"
git -C "$_r/.claude/worktrees/iso-x" commit -q --allow-empty -m iso
git -C "$_r" push -q origin iso-branch
# Squashed: never pushed, its change landed on origin/main as a
# different commit (a squash merge).
git -C "$_r" checkout -q -b sq main
git -C "$_r" checkout -q worktree-agent-squashed -- squashed
git -C "$_r" commit -q -m "squash (#1)"
git -C "$_r" push -q origin sq:main
git -C "$_r" checkout -q main
git -C "$_r" branch -q -D sq
echo x > "$_r/.claude/worktrees/agent-dirty/x"
git -C "$_r" push -q origin worktree-agent-dirty
( cd "$_r/.claude/worktrees/agent-cwd" && exec sleep 300 ) &
_pids="$_pids $!"
( cd "$_w/agent-oldcwd" && exec sleep 300 ) &
_pids="$_pids $!"
sleep 300 & _pids="$_pids $!"
git -C "$_r" worktree lock --reason \
  "claude agent agent-locked (pid $! start now)" \
  "$_r/.claude/worktrees/agent-locked"
_pushed_sha="$(git -C "$_r/.claude/worktrees/agent-pushed" rev-parse HEAD)"
# Gone: its agent died uncleanly (a reboot), its dir went, the lock
# stayed and names a pid now reused by a live process.
git -C "$_r" worktree add -q -b worktree-agent-gone \
  "$_r/.claude/worktrees/agent-gone"
git -C "$_r" worktree lock --reason \
  "claude agent agent-gone (pid $! start now)" \
  "$_r/.claude/worktrees/agent-gone"
rm -rf "$_r/.claude/worktrees/agent-gone"
mkdir -p "$LOCAL_CONFIG/worktrees"
printf 'agent-gone\tDETACHED\tabc\tt\t-\nkeep\tb\tdef\tt\t-\n' \
  > "$LOCAL_CONFIG/worktrees/app.registry"

_ps="$(echo "$_pushed_sha" | cut -c1-7)"
_snap() { { git -C "$_r" for-each-ref; git -C "$_r" worktree list \
  --porcelain; ls -a "$_w" "$_r/.git" "$_r/.git/worktrees"; \
  cat "$LOCAL_CONFIG/worktrees/app.registry"; } 2>&1; }
_before="$(_snap)"
( cd "$_r" && wt clean --agents -n ) 2>"$_t/dry"
check "dry run changes nothing" "test \"\$(_snap)\" = \"\$_before\""
check "dry run lists would-be removals" \
  "grep -qx 'would remove agent-pushed worktree-agent-pushed $_ps' \
    $_t/dry && grep -q '^would remove agent-squashed ' $_t/dry \
    && grep -q '^would remove iso-x iso-branch ' $_t/dry \
    && grep -q '^would remove agent-gone .*(dir gone)$' $_t/dry \
    && grep -qx 'would remove agent-stale worktree-agent-stale \
[0-9a-f]* (idle 2d, dirty unpushed; restore: \
refs/agent-sweep/agent-stale/wip)' $_t/dry \
    && test \$(wc -l < $_t/dry) -eq 5"

( cd "$_r" && wt clean --agents ) 2>"$_t/err"
check "pushed swept" "! test -d $_w/agent-pushed"
check "pushed head pinned" \
  "test \"\$(git -C $_r rev-parse refs/wt/agent-pushed)\" = $_pushed_sha"
check "pushed branch deleted" \
  "! git -C $_r rev-parse -q --verify refs/heads/worktree-agent-pushed"
check "pushed unregistered from git" \
  "! git -C $_r worktree list | grep -q agent-pushed"
check "squash-merged swept" "! test -d $_w/agent-squashed"
check "squash-merged branch deleted" \
  "! git -C $_r rev-parse -q --verify refs/heads/worktree-agent-squashed"
check "unpushed kept" "test -d $_w/agent-unpushed"
check "dirty kept" "test -f $_w/agent-dirty/x"
check "live cwd kept" "test -d $_w/agent-cwd"
check "live lock kept" "test -d $_w/agent-locked"
check "non-agent name swept" "! test -d $_w/iso-x"
check "prints each removed" \
  "grep -qx 'removed agent-pushed worktree-agent-pushed $_ps' $_t/err \
    && grep -q '^removed agent-squashed ' $_t/err \
    && grep -q '^removed iso-x iso-branch ' $_t/err \
    && grep -q '^removed agent-stale .*(idle 2d, dirty unpushed' $_t/err \
    && test \"\$(wc -l < $_t/err)\" -eq 5"
check "idle dirty unpushed swept" "! test -d $_w/agent-stale"
check "idle tip kept in ref" "test \"\$(git -C $_r rev-parse \
  refs/agent-sweep/agent-stale/tip)\" = $_stale_sha"
check "idle unpushed branch kept" "test \"\$(git -C $_r rev-parse \
  worktree-agent-stale)\" = $_stale_sha"
check "idle edit recoverable" "git -C $_r show \
  refs/agent-sweep/agent-stale/wip:stale | grep -qx edited"
check "idle untracked recoverable" "git -C $_r show \
  refs/agent-sweep/agent-stale/wip:untracked | grep -qx new"
check "idle wip sits on its tip" "test \"\$(git -C $_r rev-parse \
  refs/agent-sweep/agent-stale/wip^)\" = $_stale_sha"
check "idle live chat kept" "test -d $_w/agent-oldcwd"
check "new file in a new dir keeps it" "test -d $_w/agent-newfile"
check "nested repo keeps it" "test -f $_w/agent-nested/emb/u"
check "gone deleted though a live pid holds its lock" \
  "! git -C $_r worktree list | grep -q agent-gone \
    && ! test -e $_r/.git/worktrees/agent-gone"
check "gone merged branch deleted" \
  "! git -C $_r rev-parse -q --verify refs/heads/worktree-agent-gone"
check "gone registry rows dropped, others kept" \
  "! grep -q '^agent-gone' $LOCAL_CONFIG/worktrees/app.registry \
    && grep -q '^keep' $LOCAL_CONFIG/worktrees/app.registry"
check "gone not moved to trash" \
  "! ls $_r/.git/wt-trash 2>/dev/null | grep -q agent-gone"
check "gone reported" "grep -q '^removed agent-gone .*(dir gone)$' $_t/err"

kill $_pids 2>/dev/null; wait 2>/dev/null; _pids=""
( cd "$_r" && wt clean --agents ) 2>/dev/null
check "dead lock swept" "! test -d $_w/agent-locked"
check "cwd freed then swept" "! test -d $_w/agent-cwd"
sleep 1
check "trash emptied" "! test -d $_r/.git/wt-trash"

exit "$_fail"
