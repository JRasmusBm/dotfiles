#!/bin/sh
#
# tests/wt-here.sh [BIN] — `wt fix|feat <url> --here` (RAS-219) makes
# the unit as usual but types no kickoff: it hands the chat in this
# pane to `claude-fresh move` (tests/claude-fresh.sh covers the move).
# Refused, before anything is made, outside a Claude chat in tmux,
# from a unit's own worktree, and when the unit already runs a Claude.
# Temp origin, clone, config; tmux, claude-pane, claude-fresh, prio,
# flow-lead and jrb-hook are stubs.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d /tmp/wthere.XXXX)" && pwd -P)"
# wt's zsh session scripts reach the real tmux past the stub: kill that
# server, through the PATH before the stub, or it holds PTYs.
_path0="$PATH"
test -n "${KEEP:-}" || trap 'PATH="$_path0" TMUX_TMPDIR="$_t/tmux" \
  tmux kill-server 2>/dev/null; rm -rf "$_t"' EXIT
export LOCAL_CONFIG="$_t/cfg" GIT_CONFIG_GLOBAL=/dev/null \
  GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t \
  GIT_COMMITTER_EMAIL=t@t TMUX_TMPDIR="$_t/tmux" \
  PATH="$_t/stub:$_bin:$PATH" CLAUDECODE=1 \
  CLAUDE_CODE_SESSION_ID=main-sid
unset WT_PROMPT_EXTRA WT_NO_ATTACH
_fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; _fail=1; fi; }

mkdir -p "$_t/stub" "$LOCAL_CONFIG/worktrees" "$_t/tmux"
for s in prio flow-lead jrb-hook; do
  printf '#!/bin/sh\nexit 0\n' > "$_t/stub/$s"
done
printf '#!/bin/sh\nbasename "$1"\n' > "$_t/stub/tmux-session-name-from-path"
# tmux: session $BUSY exists, its pane runs claude; others don't.
cat > "$_t/stub/tmux" <<EOS
#!/bin/sh
case "\$1" in
  has-session) test "\$3" = "=\${BUSY:-}" ;;
  list-panes) echo '%9:claude' ;;
  send-keys) echo "\$*" >> "$_t/keys" ;;
esac
EOS
# claude-pane: pane %1 runs chat main-sid; `runs` any claude.
cat > "$_t/stub/claude-pane" <<'EOS'
#!/bin/sh
case "$1" in
  of) test "$2" = %1 && echo main-sid ;;
  runs) test "$3" = claude ;;
  *) exit 1 ;;
esac
EOS
printf '#!/bin/sh\nprintf "%%s|" "$@" > "%s"\n' "$_t/moved" \
  > "$_t/stub/claude-fresh"
chmod +x "$_t/stub/"*

git init -q --bare -b main "$_t/origin.git"
git clone -q "$_t/origin.git" "$_t/app" 2>/dev/null
git -C "$_t/app" commit -q --allow-empty -m base
git -C "$_t/app" push -q origin main
git -C "$_t/app" remote set-head origin main
git -C "$_t/app" worktree add -q -b fix/jrb/abc-1-unit \
  "$_t/app/.worktrees/abc-1-unit"

_url=https://linear.app/x/issue/ABC-7/move-me
here() { ( cd "$1" && wt fix "$_url" --here ) >"$_t/out" 2>"$_t/err"; }
made() { git -C "$_t/app" rev-parse -q --verify fix/jrb/abc-7-move-me \
  >/dev/null; }

TMUX_PANE= here "$_t/app"
check 'no tmux pane: refused, nothing made' \
  'grep -q "none runs here" "$_t/err" && ! made'
TMUX_PANE=%2 here "$_t/app"
check 'a pane with no chat: refused, nothing made' \
  'grep -q "none runs here" "$_t/err" && ! made'
TMUX_PANE=%1 here "$_t/app/.worktrees/abc-1-unit"
check "from a unit's worktree: refused, nothing made" \
  'grep -q "already its worktree" "$_t/err" && ! made'
BUSY=abc-7-move-me TMUX_PANE=%1 here "$_t/app"
check 'the unit already runs a Claude: refused, tell it instead' \
  'grep -q "already runs a Claude: tell it" "$_t/err" && ! made'

unset BUSY; TMUX_PANE=%1 here "$_t/app"
check 'from the main checkout: the unit is made, on the board' \
  'made && grep -qx fix/jrb/abc-7-move-me "$LOCAL_CONFIG/worktrees/app"'
check 'no kickoff chat is typed into it' '! grep -qs claude "$_t/keys"'
check 'this pane'"'"'s chat moves into its cli window' \
  'case "$(cat "$_t/moved")" in
     "move|%1|$_t/app/.worktrees/abc-7-move-me|abc-7-move-me:cli|"*)
       grep -q "|You are now the abc-7-move-me unit" "$_t/moved" ;;
     *) false ;; esac'
check 'it tells the agent to end its turn now' \
  'grep -q "^End your turn now: no more tool calls" "$_t/out"'
check 'the moved chat is no creator of the unit' \
  '! grep -q main-sid "$LOCAL_CONFIG/worktrees/app.creators" 2>/dev/null'
exit $_fail
