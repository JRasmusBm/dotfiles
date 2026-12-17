#!/bin/sh
#
# tests/head-rework.sh [BIN] — `head-status rework` moves a reworked
# OWNER REVIEW child to IN PROGRESS and back, no agent turn: new
# commits while its agent works, uncommitted changes or a tip off head
# move it (its doc's Now line says so); a rebase alone, an idle agent's
# landed commit and a SHIPPING row don't; it returns (`wt rd`, the Now
# line back) once its tip landed, clean, the agent idle; conflicting
# rework stays; a hand `wt ip` stays; the Agent hook moves it at once
# for a builder, not for a read-only agent. Temp repo, HOME and
# LOCAL_CONFIG; wt faked (board moves, statuses from $FAKE/working).

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d /tmp/hrw.XXXX)" && pwd -P)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
export HOME="$_t/home" LOCAL_CONFIG="$_t/cfg" XDG_CACHE_HOME="$_t/cache" \
  FAKE="$_t/fake"
mkdir -p "$HOME" "$LOCAL_CONFIG/worktrees" "$FAKE/bin"
export PATH="$FAKE/bin:$_bin:$PATH"
_board="$LOCAL_CONFIG/worktrees/app"
printf '#!/bin/sh\nexit 1\n' > "$FAKE/bin/gh"
cat > "$FAKE/bin/wt" <<'EOF2'
#!/bin/sh
# wt ls --tsv: status in col 1, path in col 11; ip|rd: move the row.
_b="$LOCAL_CONFIG/worktrees/app"
case "$1" in
  ls) for _p in $(grep -v '^#' "$_b"); do
        _s=idle; grep -qxF "$(basename "$_p")" "$FAKE/working" 2>/dev/null \
          && _s=working
        printf '%s\t-\t-\t-\t-\t-\t-\t-\t-\t-\t%s\n' "$_s" "$_p"
      done ;;
  ip|rd)
    test -z "${FAKE_REFUSE:-}" || { echo "wt: refused" >&2; exit 1; }
    _sec='IN PROGRESS'; test "$1" = rd && _sec='OWNER REVIEW'
    _me="$(pwd -P)"
    echo "$1 $(basename "$_me")" >> "$FAKE/calls"
    awk -v me="$_me" -v sec="# $_sec" '
      $0 != me { print }
      END { }' "$_b" | awk -v me="$_me" -v sec="# $_sec" '
      { print } $0 == sec { print me }' > "$_b.new"
    mv "$_b.new" "$_b" ;;
  *) exit 1 ;;
esac
EOF2
chmod +x "$FAKE/bin/"*
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath \
  GIT_CONFIG_VALUE_0=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t \
  GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

_fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; _fail=1; fi; }

_r="$_t/app"
git init -q -b main "$_r"
mkdir -p "$_r/.jrb"
printf '#!/bin/sh\ntest "$1" = head-check || exit 1\n' > "$_r/.jrb/wt-hook"
chmod +x "$_r/.jrb/wt-hook"
trust-digest "$_r/.jrb/wt-hook" >> "$HOME/..dev.digests"
printf '.jrb\n' >> "$_r/.git/info/exclude"
export HEAD_STATUS_GATE_WAIT=1 HEAD_STATUS_CHECK_FG=1
printf 'one\n' > "$_r/a.txt"
git -C "$_r" add a.txt
git -C "$_r" commit -q -m init
git -C "$_r" update-ref refs/remotes/origin/main main
git -C "$_r" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
git -C "$_r" worktree add -q -b feat/me/abc-1-head "$_r/.worktrees/abc-1-head"
_h="$_r/.worktrees/abc-1-head"
printf 'abc-1-head\n' > "$LOCAL_CONFIG/worktrees/app.head"
_base="$(git -C "$_h" rev-parse HEAD)"
_c="$_r/.worktrees/abc-2-alpha"
git -C "$_r" worktree add -q -b fix/me/abc-2-alpha "$_c" "$_base"
printf 'abc-2-alpha\n' >> "$LOCAL_CONFIG/worktrees/app.children"
mkdir -p "$_c/.jrb"
printf '# ABC-2: alpha\nNow: on head, ready to try.\n\n## Your review\n' \
  > "$_c/.jrb/doc.md"
printf '# HEAD\n%s\n# IN PROGRESS\n# STALLED\n# OWNER REVIEW\n%s\n# SHIPPING\n' \
  "$_h" "$_c" > "$_board"

commit() {  # file, line, subject
  printf '%s\n' "$2" > "$_c/$1"
  git -C "$_c" add "$1"
  git -C "$_c" commit -q -m "$3"
}
sync() {  # autoland then rework, as sync does
  (cd "$_h" && head-status autoland && head-status rework) \
    > "$_t/out" 2> "$_t/err"
}
sec() { awk -v me="$_c" '/^#/ { s = $0 } $0 == me { print s }' "$_board"; }
now() { grep '^Now:' "$_c/.jrb/doc.md"; }
calls() { test -f "$FAKE/calls" && wc -l < "$FAKE/calls" | tr -d ' ' || echo 0; }

commit a.txt alpha 'feat: alpha (ABC-2)'
sync
check 'an owner review child on head stays put' \
  'test "$(sec)" = "# OWNER REVIEW" && test "$(calls)" = 0'

commit b.txt more 'feat: more, idle agent (ABC-2)'
sync
check "an idle agent's commit that lands at once: no move" \
  'test "$(sec)" = "# OWNER REVIEW" && test "$(calls)" = 0'

git -C "$_c" commit -q --amend --no-edit --date=now --reset-author
sync
check 'a rebase alone (same patches) is no rework' \
  'test "$(sec)" = "# OWNER REVIEW" && test "$(calls)" = 0'

echo abc-2-alpha > "$FAKE/working"
printf 'x\n' >> "$_c/a.txt"
sync
check 'uncommitted changes: in progress, the Now line says why' \
  'test "$(sec)" = "# IN PROGRESS" &&
   now | grep -q "reworking after your review (uncommitted changes)"'
sync
check 'still dirty: it stays in progress' 'test "$(sec)" = "# IN PROGRESS"'
git -C "$_c" commit -qam 'feat: the asked change (ABC-2)'
sync
check 'landed but its agent still works: stays' \
  'test "$(sec)" = "# IN PROGRESS"'
: > "$FAKE/working"
sync
check 'landed, clean, idle: back in owner review, Now line back' \
  'test "$(sec)" = "# OWNER REVIEW" &&
   test "$(now)" = "Now: on head, ready to try." &&
   grep -q "back in owner review" "$_t/err"'

echo abc-2-alpha > "$FAKE/working"
commit c.txt c 'feat: a new commit while working (ABC-2)'
sync
check 'new commits while its agent works: in progress even once landed' \
  'test "$(sec)" = "# IN PROGRESS"'
printf 'Now: added c; ready to try.\n' > "$_t/now"
gsed -i "s/^Now:.*/$(cat "$_t/now")/" "$_c/.jrb/doc.md"
: > "$FAKE/working"
sync
check "back, the agent's own Now line kept" \
  'test "$(sec)" = "# OWNER REVIEW" &&
   test "$(now)" = "Now: added c; ready to try."'

# Conflicting rework: head gets a commit of its own on a.txt.
printf 'head\n' > "$_h/a.txt"
git -C "$_h" commit -qam 'chore: head edits a (ABC-1)'
commit a.txt clash 'feat: clash with head (ABC-2)'
sync; sync
check 'a tip that cannot land: in progress, and it stays' \
  'test "$(sec)" = "# IN PROGRESS" && now | grep -q "not on head"'
git -C "$_h" reset -q --hard HEAD~1
sync; sync
check 'once it lands: back' 'test "$(sec)" = "# OWNER REVIEW"'

# A hand `wt ip` is not ours to undo.
(cd "$_c" && wt ip)
sync
check 'a hand wt ip stays in progress' 'test "$(sec)" = "# IN PROGRESS"'
(cd "$_c" && wt rd)

# SHIPPING never moves.
awk -v me="$_c" '$0 != me' "$_board" | awk -v me="$_c" \
  '{ print } $0 == "# SHIPPING" { print me }' > "$_board.n"
mv "$_board.n" "$_board"
echo abc-2-alpha > "$FAKE/working"
commit d.txt d 'fix: ci after the word (ABC-2)'
sync
check 'a SHIPPING row with new commits stays' 'test "$(sec)" = "# SHIPPING"'
awk -v me="$_c" '$0 != me' "$_board" | awk -v me="$_c" \
  '{ print } $0 == "# OWNER REVIEW" { print me }' > "$_board.n"
mv "$_board.n" "$_board"
: > "$FAKE/working"
sync

hook() {  # subagent type
  printf '{"cwd":"%s","tool_name":"Agent","tool_input":{"subagent_type":"%s"}}' \
    "$_c" "$1" | head-status rework start --hook
}
hook Explore
check 'the Agent hook: a read-only agent moves nothing' \
  'test "$(sec)" = "# OWNER REVIEW"'
hook general-purpose
check 'the Agent hook: a builder dispatched moves it at once' \
  'test "$(sec)" = "# IN PROGRESS" && now | grep -q "builder was dispatched"'
sync
check 'nothing changed by it: back once idle' \
  'test "$(sec)" = "# OWNER REVIEW"'

exit $_fail
