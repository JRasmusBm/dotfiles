#!/bin/sh
#
# tests/wt-focus-work.sh [BIN] — RAS-311: a `wt fx` row moves to
# # IN PROGRESS on its agent's real work (wt-focus-work, the
# PreToolUse hook: a builder Agent, an edit in the worktree outside
# .jrb/, a background Bash), its note kept aside; a Q&A turn's tools
# (Read, a plain Bash, a read-only Agent, a doc edit) leave it. The
# stall sweep (`wt stall`) returns it with its note, Linear and the
# inbox untouched; a hand park meanwhile wins. Temp repo and
# LOCAL_CONFIG; tmux, Linear and the other neighbours are logging fakes.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d /tmp/wfw.XXXX)" && pwd -P)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
unset TMUX TMUX_PANE CLAUDECODE
export LOCAL_CONFIG="$_t/cfg" FAKE="$_t/fake"
mkdir -p "$LOCAL_CONFIG/worktrees" "$FAKE/bin"
for c in tmux notif notify tsp docker-slot wt-tell lin freeze \
  tmux-session-name-from-path jrb-hook gh; do
  printf '#!/bin/sh\necho "%s $*" >> "$FAKE/calls"\nexit 1\n' "$c" \
    > "$FAKE/bin/$c"
  chmod +x "$FAKE/bin/$c"
done
export PATH="$FAKE/bin:$_bin:$PATH"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath \
  GIT_CONFIG_VALUE_0=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t \
  GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

_fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; _fail=1; fi; }

_r="$_t/app"
git init -q -b main "$_r"
git -C "$_r" commit -q --allow-empty -m init
_w="$_r/.worktrees/x"
git -C "$_r" worktree add -q -b fix/jrb/x "$_w"
_of="$LOCAL_CONFIG/worktrees/app"
printf '%s\n' '# IN PROGRESS' '# STALLED' '# OWNER REVIEW' \
  '# NEEDS FOCUS' > "$_of"
(cd "$_w" && wt fx 'pick a colour') 2>>"$_t/err"
: > "$FAKE/calls"

insec() { awk -v s="# $1" '/^# /{c=$0} $0=="fix/jrb/x"{f=(c==s)}
  END{exit !f}' "$_of"; }
note() { cut -f3 "$_of.needsfocus" 2>/dev/null; }
away() { cut -f3 "$_of.focusaway" 2>/dev/null; }
hook() {  # tool, tool_input JSON
  printf '{"tool_name":"%s","tool_input":%s,"cwd":"%s"}' "$1" "$2" "$_w" \
    | wt-focus-work 2>>"$_t/err"
}
sweep() { (cd "$_r" && wt stall fix/jrb/x x) 2>>"$_t/err"; }

check 'wt fx parks it under # NEEDS FOCUS with its note' \
  'insec "NEEDS FOCUS" && test "$(note)" = "pick a colour"'

hook Read "{\"file_path\":\"$_w/a\"}"
hook Bash '{"command":"ls"}'
hook Agent '{"subagent_type":"Explore","prompt":"look"}'
hook Edit "{\"file_path\":\"$_w/.jrb/doc.md\"}"
hook Write '{"file_path":"/tmp/elsewhere.txt"}'
check 'a Q&A turn (read, plain bash, Explore, doc or outside edit): stays' \
  'insec "NEEDS FOCUS" && test "$(note)" = "pick a colour"'

hook Edit "{\"file_path\":\"$_w/a.txt\"}"
check 'an edit in the worktree: # IN PROGRESS, note kept aside' \
  'insec "IN PROGRESS" && test -z "$(note)" &&
   test "$(away)" = "pick a colour"'
check 'board only: Linear and the inbox untouched' \
  '! grep -q "^lin\|^notif" "$FAKE/calls"'

sweep
check 'nothing moves it: back under # NEEDS FOCUS with its note, silently' \
  'insec "NEEDS FOCUS" && test "$(note)" = "pick a colour" &&
   test -z "$(away)" && ! grep -q "^lin\|^notif\|^notify" "$FAKE/calls"'

hook Agent '{"subagent_type":"general-purpose","prompt":"build"}'
check 'a builder Agent moves it' 'insec "IN PROGRESS"'
sweep
hook Bash '{"command":"sleep 60","run_in_background":true}'
check 'a background Bash moves it' 'insec "IN PROGRESS"'

(cd "$_w" && wt ip) 2>>"$_t/err"
sweep
check 'a hand wt ip meanwhile wins: no return, the sweep stalls it' \
  'insec STALLED && test -z "$(away)" && test -z "$(note)"'

(cd "$_w" && wt fx 'new note') 2>>"$_t/err"
hook Edit "{\"file_path\":\"$_w/a.txt\"}"
(cd "$_w" && wt fx 'newer note') 2>>"$_t/err"
check 'a hand wt fx meanwhile wins: its new note, nothing kept aside' \
  'insec "NEEDS FOCUS" && test "$(note)" = "newer note" &&
   test -z "$(away)"'

(cd "$_w" && wt rt) 2>>"$_t/err"
hook Edit "{\"file_path\":\"$_w/a.txt\"}"
check 'a row in another section: the hook leaves it' \
  'insec "TEAM REVIEW"'

test "$_fail" = 0 && echo "all passed" || { cat "$_t/err"; exit 1; }
