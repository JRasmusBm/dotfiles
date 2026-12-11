#!/bin/sh
#
# tests/claude-pane-next.sh [BIN] — a chat restarted by hand in its
# worktree (a bare `claude`, no claude-fresh successor row) is found
# as the chat live there now, so a tell to the old id (a head's
# children name it in <repo>.creators) never resumes it beside the
# live one. A main checkout's old id stays itself: its chats share
# the cwd. A throwaway tmux server, CLAUDE_CONFIG_DIR a temp dir.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/cpn.XXXX)"
_t="$(cd "$_t" && pwd -P)"
unset TMUX TMUX_PANE
export TMUX_TMPDIR="$_t/s" CLAUDE_CONFIG_DIR="$_t/cc" LOCAL_CONFIG="$_t/cfg"
trap 'tmux kill-server 2>/dev/null; rm -rf "$_t"' EXIT
mkdir -p "$TMUX_TMPDIR" "$CLAUDE_CONFIG_DIR/sessions" \
  "$CLAUDE_CONFIG_DIR/projects/p" "$LOCAL_CONFIG" "$_t/fake" \
  "$_t/repo/.worktrees/head"
printf '#!/bin/sh\nexit 1\n' > "$_t/fake/claude-fresh"
chmod +x "$_t/fake/claude-fresh"
export PATH="$_t/fake:$_bin:$PATH"
_fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; _fail=1; fi; }

_wt="$_t/repo/.worktrees/head"
# Transcripts: the old chats, gone.
printf '{"cwd":"%s"}\n' "$_wt" > "$CLAUDE_CONFIG_DIR/projects/p/old.jsonl"
printf '{"cwd":"%s"}\n' "$_t/repo" > "$CLAUDE_CONFIG_DIR/projects/p/main.jsonl"

# The live chat: a child of the pane's shell, its session file names it.
tmux -f /dev/null new-session -d -s head -c "$_wt" "sh -c 'sleep 300'"
sleep 0.3
_pane="$(tmux display -p -t head '#{pane_id}')"
_pid="$(pgrep -P "$(tmux display -p -t head '#{pane_pid}')" sleep \
  || tmux display -p -t head '#{pane_pid}')"
printf '{"sessionId":"new","cwd":"%s","tmux":"head:@0.%s"}\n' \
  "$_wt" "$_pane" > "$CLAUDE_CONFIG_DIR/sessions/$_pid.json"

check "the live chat is found by its id" \
  '[ "$(claude-pane new)" = "$_pane" ]'
check "an old id in that worktree answers as the live chat" \
  '[ "$(claude-pane old)" = "$_pane" ]'
check "open on the old id opens no window" \
  '[ "$(claude-pane open old)" = "$_pane" ] \
    && [ "$(tmux list-windows -t head | wc -l | tr -d " ")" = 1 ]'
check "a main checkout's old id stays itself (not live)" \
  '! claude-pane main >/dev/null'
exit "$_fail"
