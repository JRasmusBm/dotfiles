#!/bin/sh
#
# tests/wt-tell-no-chat.sh [BIN] — scenarios for a tell to a worktree
# no chat ran in (RAS-147: `claude --continue` there failed and pinged
# 806 times). The chat that made it (<repo>.creators) takes the tell,
# else a fresh chat starts there with it; a failed revive pings once
# per worktree and reason. A throwaway tmux server whose `cli` pane is
# a shell; claude, claude-pane, claude-fresh, run-slot, wt and notify
# are logging fakes first on PATH (claude-pane's own `failed` runs for
# real); LOCAL_CONFIG and CLAUDE_CONFIG_DIR are a temp dir. Nothing
# real is touched. BIN defaults to this checkout's bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/wtn.XXXX)"
unset TMUX TMUX_PANE WT_TELL_SID WT_TELL_NO_REVIVE RUN_SLOT_PENDING \
  RUN_SLOT_ID CLAUDE_CODE_SESSION_ID
export TMUX_TMPDIR="$_t/s" LOCAL_CONFIG="$_t/cfg" \
  CLAUDE_CONFIG_DIR="$_t/cc" FAKE="$_t/fake"
test -n "${KEEP:-}" || trap 'tmux kill-server 2>/dev/null; rm -rf "$_t"' EXIT
mkdir -p "$TMUX_TMPDIR" "$LOCAL_CONFIG/worktrees" \
  "$CLAUDE_CONFIG_DIR/sessions" "$FAKE"
export PATH="$FAKE:$_bin:$PATH"
_fail=0
ok() { echo "ok   $1"; }
no() { echo "FAIL $1"; _fail=1; }
check() { if eval "$2"; then ok "$1"; else no "$1"; fi; }

# claude-pane: <sid> runs in $FAKE_PANE when set; its cwd is $FAKE_CWD.
cat > "$FAKE/claude-pane" <<EOF
#!/bin/sh
echo "\$*" >> "\$FAKE/pane"
case "\$1" in
  failed) exec "$_bin/claude-pane" "\$@" ;;
  of) exit 1 ;;
  runs) test -n "\$2" || { echo "claude-pane: 2: pane" >&2; exit 2; }
    test -n "\${FAKE_PANE:-}" && test "\$2" = "\$FAKE_PANE" ;;
  cwd) test -n "\${FAKE_CWD:-}" && echo "\$FAKE_CWD" ;;
  *) test -n "\${FAKE_PANE:-}" && echo "\$FAKE_PANE" || exit 1 ;;
esac
EOF
cat > "$FAKE/claude-fresh" <<'EOF'
#!/bin/sh
echo "${FAKE_RESUME:---continue}"
EOF
cat > "$FAKE/claude" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$FAKE/claude.log"
EOF
cat > "$FAKE/run-slot" <<'EOF'
#!/bin/sh
echo "$*" >> "$FAKE/slot"
exit 0
EOF
cat > "$FAKE/wt" <<'EOF'
#!/bin/sh
echo "$*" >> "$FAKE/wt.log"
tmux -f /dev/null new-session -d -s "$2" -n cli -c "$PWD" "env PATH='$PATH' sh"
sleep 0.5
EOF
cat > "$FAKE/claude-msg" <<'EOF'
#!/bin/sh
printf '%s|%s\n' "$1" "$2" >> "$FAKE/msg"
echo mid-1
EOF
# notify: a pending inbox row, its ref in field 10, as the real one.
cat > "$FAKE/notify" <<'EOF'
#!/bin/sh
echo "$*" >> "$FAKE/pinged"
printf '1\tc\t%s\t%s\tp\t\t\t%s\t\t%s\n' "$1" "$2" "${NOTIFY_CLASS:-}" \
  "${NOTIFY_REF:-}" >> "$LOCAL_CONFIG/notifications"
EOF
printf '#!/bin/sh\n' > "$FAKE/notif"
printf '#!/bin/sh\nfalse\n' > "$FAKE/claude-rc-dialog"
chmod +x "$FAKE"/*

_repo="$_t/repo"
_w="$_repo/.worktrees/w"
mkdir -p "$_w"
_cr=cccccccc-0000-0000-0000-000000000000
_pd="$CLAUDE_CONFIG_DIR/projects/$(cd "$_w" && pwd -P \
  | sed 's/[^A-Za-z0-9]/-/g')"
reset() {
  rm -f "$FAKE/pane" "$FAKE/slot" "$FAKE/claude.log" "$FAKE/wt.log" \
    "$FAKE/msg" "$FAKE/pinged" "$LOCAL_CONFIG/wt-told" \
    "$LOCAL_CONFIG/wt-tell-sent" "$LOCAL_CONFIG/notifications" \
    "$LOCAL_CONFIG/worktrees/repo.creators"
  rm -rf "$_pd"; mkdir -p "$_pd"
  tmux kill-server 2>/dev/null
  unset FAKE_PANE FAKE_CWD FAKE_RESUME
}
shell_pane() {
  tmux -f /dev/null new-session -d -s w -n cli -x 200 -y 30 -c "$_w" \
    "env PATH='$PATH' sh"
  sleep 0.5
}
tell() { ( cd "$_t" && wt-tell "$_w" "$1" "ping $1" "do $1" ); }

echo "# no chat, its creator's checkout is there: the creator is told"
reset
shell_pane
mkdir -p "$_t/main"
printf 'w\t%s\n' "$_cr" > "$LOCAL_CONFIG/worktrees/repo.creators"
export FAKE_CWD="$_t/main"
tell ci
check "the creator's chat is revived" "grep -qx 'revive $_cr' '$FAKE/slot'"
check "the tell pends for the creator" "grep -q '^pend tell:w:ci' '$FAKE/slot'"
check "no --continue in the worktree" "! test -e '$FAKE/claude.log'"
check "nothing pinged" "! test -e '$FAKE/pinged'"

echo "# no chat, its creator runs: the creator gets it, naming the worktree"
reset
shell_pane
printf 'w\t%s\n' "$_cr" > "$LOCAL_CONFIG/worktrees/repo.creators"
tmux new-session -d -s main -n cli sh
export FAKE_PANE="$(tmux display-message -p -t '=main:cli' '#{pane_id}')"
tell ci
check "the creator's chat gets the message" \
  "grep -q '^$_cr|For worktree $_w, which you made.*do ci' '$FAKE/msg'"
check "no chat starts in the worktree" "! test -e '$FAKE/claude.log'"

echo "# no chat, made from a head's chat: a fresh chat here, never the head"
reset
shell_pane
printf 'w\t%s\n' "$_cr" > "$LOCAL_CONFIG/worktrees/repo.creators"
printf 'head\n' > "$LOCAL_CONFIG/worktrees/repo.head"
tmux new-session -d -s main -n cli sh
export FAKE_PANE="$(tmux display-message -p -t '=main:cli' '#{pane_id}')"
export FAKE_CWD="$_repo/.worktrees/head"
tell ci
sleep 1
rm -f "$LOCAL_CONFIG/worktrees/repo.head"
check "the head's chat is not told" "! test -e '$FAKE/msg'"
check "the head's chat is not revived" "! grep -q '^revive' '$FAKE/slot' 2>/dev/null"
check "a fresh chat here has the tell" "grep -q 'do ci' '$FAKE/claude.log'"

echo "# no chat, no creator: a fresh chat starts with the tell"
reset
shell_pane
_out="$(tell ci)"
sleep 1
check "claude starts with the tell as its prompt" \
  "grep -q 'No chat ran in this worktree before you. do ci' '$FAKE/claude.log'"
check "sent to the chat it started, not told yet" \
  "grep -q '^$_w	ci	[0-9a-f-]*	prompt	' '$LOCAL_CONFIG/wt-tell-sent' \
    && ! test -s '$LOCAL_CONFIG/wt-told'"
check "it says so" "test '$_out' = 'started a chat in w with the tell'"
check "no --continue" "! grep -q -- --continue '$FAKE/claude.log'"
check "pends until that chat answers" "grep -q '^pend tell:w:ci' '$FAKE/slot'"
awk -F '\t' -v OFS='\t' '{ $5 -= 31 } 1' "$LOCAL_CONFIG/wt-tell-sent" \
  > "$_t/s2" && mv "$_t/s2" "$LOCAL_CONFIG/wt-tell-sent"
wt-tell --settle
check "it never took the prompt: told, with a ping" \
  "grep -qxF '$_w	ci' '$LOCAL_CONFIG/wt-told' \
    && grep -q \"fresh chat with it didn't start\" '$FAKE/pinged'"
tell ci
check "a second call is a no-op" "test \"\$(grep -c . '$FAKE/claude.log')\" = 1"

echo "# no chat, its creator is gone: a fresh chat starts"
reset
shell_pane
printf 'w\t%s\n' "$_cr" > "$LOCAL_CONFIG/worktrees/repo.creators"
export FAKE_CWD="$_t/gone"
tell ci
sleep 1
check "the fresh chat has the tell" "grep -q 'do ci' '$FAKE/claude.log'"
check "the creator is not revived" "! grep -q '^revive' '$FAKE/slot'"

echo "# a named sender: the fresh chat's prompt carries it"
reset
shell_pane
CLAUDE_MSG_FROM="wd ship (jrb)" tell ci >/dev/null
sleep 1
check "in claude-msg's envelope" \
  "grep -q 'cross-session-message from=.wd ship (jrb).' '$FAKE/claude.log'"

echo "# no chat, no tmux session: wt open makes it, then a fresh chat"
reset
tell ci
sleep 1
check "wt open ran" "grep -qx 'open w' '$FAKE/wt.log'"
check "the fresh chat has the tell" "grep -q 'do ci' '$FAKE/claude.log'"

echo "# no session, called from a shell pane inside tmux: no crash"
reset
tmux -f /dev/null new-session -d -s other -n cli "env PATH='$PATH' sh"
touch "$_pd/ssss.jsonl"
_err="$(TMUX="$TMUX_TMPDIR/tmux-$(id -u)/default,1,0" \
  TMUX_PANE="$(tmux display-message -p -t '=other:cli' '#{pane_id}')" \
  tell ci 2>&1 >/dev/null)"
check "nothing on stderr" "test -z \"\$_err\""
check "wt open revives the worktree" "grep -qx 'open w' '$FAKE/wt.log'"
check "the tell pends" "grep -q '^pend tell:w:ci' '$FAKE/slot'"

echo "# a chat ran there: revived as before"
reset
shell_pane
export FAKE_RESUME="--resume ssss"
touch "$_pd/ssss.jsonl"
tell ci
check "run-slot revives the pane" "grep -q '^revive %' '$FAKE/slot'"
check "the tell pends" "grep -q '^pend tell:w:ci' '$FAKE/slot'"
check "no fresh chat" "! test -e '$FAKE/claude.log'"

echo "# its only chat is archived (.jsonl.gz): revived, not buried"
reset
shell_pane
touch "$_pd/ssss.jsonl.gz"
tell ci
check "no fresh chat" "! test -e '$FAKE/claude.log'"
check "the tell pends" "grep -q '^pend tell:w:ci' '$FAKE/slot'"

echo "# a failed revive pings once per worktree and reason"
reset
( cd "$_w" && claude-pane failed --continue
  claude-pane failed --continue
  claude-pane failed --resume x ) 2>/dev/null
check "two pings: one per reason" \
  "test \"\$(grep -c . '$FAKE/pinged')\" = 2"
grep -v 'failed:w:--continue' "$LOCAL_CONFIG/notifications" \
  > "$_t/n" && mv "$_t/n" "$LOCAL_CONFIG/notifications"
( cd "$_w" && claude-pane failed --continue ) 2>/dev/null
check "seen, it pings again" "test \"\$(grep -c . '$FAKE/pinged')\" = 3"

exit "$_fail"
