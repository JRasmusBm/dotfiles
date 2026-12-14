#!/bin/sh
#
# tests/wt-head-child.sh [BIN] — `wt fix` run in a head's worktree, or
# in one of its children's, makes the new worktree that head's child
# (<repo>.children) off origin/<base>, never off the child's own
# commits (RAS-186); run in a worktree that is neither, it is no
# child and starts at HEAD, unless the repo has a default head, which
# it joins. A child's kickoff names the head-child skill (RAS-195). Temp origin, clone, config; tmux, prio, flow-lead
# and jrb-hook are stubs.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d /tmp/wthc.XXXX)" && pwd -P)"
# wt's zsh session scripts reach the real tmux past the stub: kill that
# server, through the PATH before the stub, or it holds PTYs.
_path0="$PATH"
test -n "${KEEP:-}" || trap 'PATH="$_path0" TMUX_TMPDIR="$_t/tmux" \
  tmux kill-server 2>/dev/null; rm -rf "$_t"' EXIT
export LOCAL_CONFIG="$_t/cfg" GIT_CONFIG_GLOBAL=/dev/null \
  GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t \
  GIT_COMMITTER_EMAIL=t@t WT_NO_ATTACH=1 TMUX_TMPDIR="$_t/tmux" \
  PATH="$_t/stub:$_bin:$PATH"
unset CLAUDECODE CLAUDE_CODE_SESSION_ID WT_PROMPT_EXTRA
_fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; _fail=1; fi; }

mkdir -p "$_t/stub" "$LOCAL_CONFIG/worktrees" "$_t/tmux"
for s in tmux prio flow-lead jrb-hook tmux-session-name-from-path; do
  printf '#!/bin/sh\nexit 0\n' > "$_t/stub/$s"
  chmod +x "$_t/stub/$s"
done
# tmux: no session yet, so wt types the kickoff (logged) into a new one.
cat > "$_t/stub/tmux" <<EOS
#!/bin/sh
case "\$1" in has-session) exit 1 ;; send-keys) echo "\$*" >> "$_t/keys" ;; esac
exit 0
EOS

git init -q --bare -b main "$_t/origin.git"
git clone -q "$_t/origin.git" "$_t/app" 2>/dev/null
git -C "$_t/app" commit -q --allow-empty -m base
git -C "$_t/app" push -q origin main
git -C "$_t/app" remote set-head origin main
_base="$(git -C "$_t/app" rev-parse HEAD)"
for s in abc-1-head abc-2-child abc-3-loose; do
  git -C "$_t/app" worktree add -q -b "fix/jrb/$s" "$_t/app/.worktrees/$s"
  git -C "$_t/app/.worktrees/$s" commit -q --allow-empty -m "$s work"
done
echo abc-1-head > "$LOCAL_CONFIG/worktrees/app.heads"
printf 'abc-2-child\tabc-1-head\n' > "$LOCAL_CONFIG/worktrees/app.children"

fix() { ( cd "$_t/app/.worktrees/$1" && wt fix "$2" ) >/dev/null 2>&1; }
at() { git -C "$_t/app" rev-parse "fix/jrb/$1" 2>/dev/null; }
child() { grep -qx "$1	abc-1-head" "$LOCAL_CONFIG/worktrees/app.children"; }

fix abc-1-head "from head"
check 'started in the head: its child, off origin/main' \
  'child from-head && test "$(at from-head)" = "$_base"'
fix abc-2-child "from child"
check 'started in a child: the same head'"'"'s child, off origin/main' \
  'child from-child && test "$(at from-child)" = "$_base"'
echo abc-0-other >> "$LOCAL_CONFIG/worktrees/app.heads"
fix abc-3-loose "from loose"
check 'started in a worktree on no head: no child, at its HEAD' \
  '! grep -q "^from-loose" "$LOCAL_CONFIG/worktrees/app.children" &&
   test "$(at from-loose)" = "$(at abc-3-loose)"'
kickoff() { sed -nE 's#.*cat ([^)]*)\).*#\1#p' "$_t/keys" | tail -1 \
  | xargs cat; }
fix abc-1-head https://linear.app/x/issue/ABC-9/kid
check 'a child'"'"'s kickoff: run head-child first' \
  'kickoff | grep -q "You land on head branch abc-1-head: run the head-child skill first"'
fix abc-3-loose https://linear.app/x/issue/ABC-8/loose
check 'no head: no head-child in the kickoff' '! kickoff | grep -q head-child'
git -C "$_t/app" worktree add -q -b fix/jrb/abc-4-clean \
  "$_t/app/.worktrees/abc-4-clean" origin/main
echo abc-1-head > "$LOCAL_CONFIG/worktrees/app.default-head"
fix abc-4-clean https://linear.app/x/issue/ABC-7/joins
check 'started on no head, a default head: joins it, the kickoff says so' \
  'child abc-7-joins && kickoff | grep -q "head branch abc-1-head"'
exit $_fail
