#!/bin/sh
#
# tests/wt-tell-busy.sh [BIN] — scenarios for bin/wt-tell's delivery
# (RAS-79: a tell to a busy agent goes to its chat as a Claude Code
# message, claude-msg, queued till its next turn, instead of exit 1;
# an idle one waits its turn in run-slot first). A throwaway tmux
# server whose `cli` pane reads as Claude; claude-pane, claude-msg,
# run-slot and notif are logging fakes first on PATH; LOCAL_CONFIG and
# CLAUDE_CONFIG_DIR are a temp dir. Nothing real is touched. BIN
# defaults to this checkout's bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/wtb.XXXX)"
unset TMUX TMUX_PANE WT_TELL_SID WT_TELL_NO_REVIVE RUN_SLOT_PENDING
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

_sid=aaaaaaaa-0000-0000-0000-000000000000
cat > "$FAKE/claude-pane" <<EOF
#!/bin/sh
echo "\$*" >> "\$FAKE/pane"
case "\$1" in
  of) echo $_sid ;;
  starting) exit 1 ;;
  runs) test -z "\$FAKE_CLOSED" ;;
  cwd) test -n "\$FAKE_CWD" && echo "\$FAKE_CWD" ;;
  *) test -n "\$FAKE_PANE" && echo "\$FAKE_PANE" || exit 1 ;;
esac
EOF
cat > "$FAKE/claude-msg" <<'EOF'
#!/bin/sh
echo claude-msg >> "$FAKE/order"
sleep "${FAKE_MSG_SLEEP:-0}"
test "${FAKE_MSG_RC:-0}" = 0 || exit "$FAKE_MSG_RC"
printf '%s|%s\n' "$1" "$2" >> "$FAKE/msg"
echo "mid-$(grep -c . "$FAKE/msg")"
EOF
# FAKE_DIALOG=1: the pane shows the Remote Control dialog.
cat > "$FAKE/claude-rc-dialog" <<'EOF'
#!/bin/sh
echo "dialog $1" >> "$FAKE/order"
test -n "${FAKE_DIALOG:-}"
EOF
cat > "$FAKE/run-slot" <<'EOF'
#!/bin/sh
echo "$*" >> "$FAKE/slot"
test "$1" = gate && exit "${FAKE_GATE_RC:-0}"
exit 0
EOF
printf '#!/bin/sh\n' > "$FAKE/notif"
printf '#!/bin/sh\necho "$*" >> "$FAKE/pinged"\n' > "$FAKE/notify"
chmod +x "$FAKE/claude-pane" "$FAKE/claude-msg" "$FAKE/run-slot" \
  "$FAKE/claude-rc-dialog" \
  "$FAKE/notif" "$FAKE/notify"

# A pane whose command reads as `claude`: a tiny binary of that name
# running a sleeping script under sh (a copied binary won't start on
# macOS).
printf '%s\n' '#include <unistd.h>' '#include <sys/wait.h>' \
  'int main(int c, char **v) { int s; pid_t p = fork();' \
  '  if (!p) { execv("/bin/sh", v); return 127; }' \
  '  waitpid(p, &s, 0); return 0; }' > "$_t/c.c"
cc -o "$FAKE/claude" "$_t/c.c" || { echo "FAIL no cc"; exit 1; }
printf '#!/bin/sh\nexec sleep 600\n' > "$_t/claude.sh"

_w="$_t/repo/.worktrees/w"
mkdir -p "$_w"
tmux new-session -d -s w -n cli -x 120 -y 30 \
  "exec '$FAKE/claude' '$_t/claude.sh'"
sleep 0.5
check "the fake pane reads as claude" \
  'test "$(tmux display-message -p -t "=w:cli" "#{pane_current_command}")" = claude'

status() {
  printf '{"sessionId":"%s","status":"%s"}\n' "$_sid" "$1" \
    > "$CLAUDE_CONFIG_DIR/sessions/4242.json"
}
fresh() {
  rm -f "$LOCAL_CONFIG/wt-told" "$LOCAL_CONFIG/wt-tell-sent" "$FAKE/msg" \
    "$FAKE/slot" "$FAKE/pinged" "$FAKE/pane" "$FAKE/order"
}
# tell KEY [PROMPT]: runs wt-tell, sets _rc and _out.
tell() {
  _out="$(wt-tell "$_w" "$1" "ping $1" "${2:-hello $1}" 2>"$_t/err")"
  _rc=$?
}
told() { grep -qxF "$_w	$1" "$LOCAL_CONFIG/wt-told" 2>/dev/null; }
sent() { grep -q "^$_w	$1	" "$LOCAL_CONFIG/wt-tell-sent" 2>/dev/null; }
gated() { grep -q '^gate tell ' "$FAKE/slot" 2>/dev/null; }

echo "== 1. busy chat"
fresh; status busy; tell k1
check "exits 0" 'test "$_rc" = 0'
check "claude-msg got the sid and the prompt" \
  'test "$(cat "$FAKE/msg")" = "$_sid|hello k1"'
check "run-slot gate not called" '! gated'
check "sent, pending its read" 'sent k1'
check "run-slot keeps it until told" \
  'grep -q "^pend tell:w:k1 -- .*wt-tell" "$FAKE/slot"'
check "not told yet" '! told k1'
check "stdout says sent" \
  'case "$_out" in "sent w"*) true ;; *) false ;; esac'

echo "== 2. idle chat, room"
fresh; status idle; FAKE_GATE_RC=0; export FAKE_GATE_RC; tell k2
check "exits 0" 'test "$_rc" = 0'
check "gated as a tell" 'grep -q "^gate tell tell:w:k2 -- " "$FAKE/slot"'
check "claude-msg called" 'test "$(cat "$FAKE/msg")" = "$_sid|hello k2"'
check "sent recorded" 'sent k2'

echo "== 3. idle chat, no room"
fresh; status idle; FAKE_GATE_RC=75; TMUX_PANE=%77 tell k3
check "exits 0" 'test "$_rc" = 0'
check "says queued" 'case "$_out" in queued*) true ;; *) false ;; esac'
check "the queued run keeps the sender's pane" \
  'grep -q "WT_TELL_FROM=%77 " "$FAKE/slot"'
check "claude-msg not called" 'test ! -s "$FAKE/msg"'
check "wt-told not written" 'test ! -s "$LOCAL_CONFIG/wt-told"'
FAKE_GATE_RC=0

# RAS-159: a refused claude-msg exited 1 and wt-sync retried it
# silently each minute (exp-1912: idle 12-07 16:15 on).
echo "== 4. busy chat, socket refuses: not delivered, loudly, once"
fresh; status busy; FAKE_MSG_RC=1; export FAKE_MSG_RC; tell k4
check "exits 0: no retry" 'test "$_rc" = 0'
check "not sent" '! sent k4'
check "stderr names the chat" 'grep -q "could not hand it to chat $_sid" "$_t/err"'
check "pinged me once, naming the chat" \
  'test "$(grep -c "chat $_sid" "$FAKE/pinged")" = 1'
tell k4
check "again: no second ping" 'test "$(grep -c . "$FAKE/pinged")" = 1'
fresh; status busy; RUN_SLOT_PENDING=1 WT_TELL_FROM=%77 tell k4
unset RUN_SLOT_PENDING WT_TELL_FROM # sh keeps them after a function
check "queued: settled" 'test "$_rc" = 0'
check "queued: its sender is told (fallback ping)" \
  'grep -q "Your wt-tell k4 to w, queued earlier, was not delivered" "$FAKE/pinged"'
fresh; status busy; export FAKE_CLOSED=1; tell k4
check "closed meanwhile: pends, no ping" \
  'grep -q "^pend tell:w:k4 -- " "$FAKE/slot" && test ! -s "$FAKE/pinged"'
unset FAKE_CLOSED; FAKE_MSG_RC=0

# RAS-162: a used key dropped new text with no word (12-08: relays to
# 5 children never arrived).
echo "== 5. once per key, and the caller learns it"
fresh; status busy; tell k5; tell k5 "new text"
check "second call exits 0" 'test "$_rc" = 0'
check "only one message sent, while unread" \
  'test "$(grep -c . "$FAKE/msg")" = 1'
check "sent, unread: stderr says not sent and why" \
  'grep -q "^not sent: w already has a tell under key k5 (sent .*, not read yet); a new message needs a new key" "$_t/err"'
fresh; printf '%s\tk5\n' "$_w" > "$LOCAL_CONFIG/wt-told"
cp "$LOCAL_CONFIG/wt-told" "$_t/told0"; tell k5 "new text"
check "told: exits 0" 'test "$_rc" = 0'
check "told: nothing sent" 'test ! -s "$FAKE/msg"'
check "told: stderr says not sent" \
  'grep -q "^not sent: w already has a tell under key k5 (told, read)" "$_t/err"'
check "told: wt-told unchanged" 'cmp -s "$_t/told0" "$LOCAL_CONFIG/wt-told"'
fresh; tell - one; tell - two
check "key -: twice delivers twice" 'test "$(grep -c . "$FAKE/msg")" = 2'
check "key -: fresh hand: keys" \
  'test "$(cut -f2 "$LOCAL_CONFIG/wt-tell-sent" | grep "^hand:" | sort -u | grep -c .)" = 2'
check "key -: no not-sent line" '! grep -q "not sent" "$_t/err"'

echo "== 6. open w8 rides along"
fresh; status busy
_until="$(date -v+2H +%FT%H:%M)"
printf 'w\tb/w\t%s\twaiting on CI\t100\n' "$_until" \
  > "$LOCAL_CONFIG/worktrees/repo.waiting"
tell k6
check "the prompt names the open w8" \
  'grep -q "^$_sid|hello k6 Your wt w8 is still open: waiting on CI, until $(echo "$_until" | tr T " ")\." "$FAKE/msg"'
check "and how to end it" 'grep -q "run wt w8 done" "$FAKE/msg"'
rm -f "$LOCAL_CONFIG/worktrees/repo.waiting"

echo "== 6b. an --on merge w8 rides along as its event, not overdue"
fresh; status busy
printf 'w\tb/w\t\t#9 merged\t100\t/r\tmerge:#9\n' \
  > "$LOCAL_CONFIG/worktrees/repo.waiting"
tell k6b
check "the prompt says waiting on the event" \
  'grep -q "^$_sid|hello k6b Your wt w8 is still open: waiting on merge:#9\." "$FAKE/msg"'
check "not overdue" '! grep -q "overdue" "$FAKE/msg"'
check "no '#9 merged'" '! grep -q "#9 merged" "$FAKE/msg"'
rm -f "$LOCAL_CONFIG/worktrees/repo.waiting"

# RAS-100: a pending tell (run-slot pump) to a chat by sid that runs
# nowhere. Its checkout gone, it pings once and settles; there, it is
# revived and stays pending.
_gone=bbbbbbbb-0000-0000-0000-000000000000
echo "== 7. sid's chat cwd gone, pending run"
fresh; export WT_TELL_SID="$_gone" RUN_SLOT_PENDING=1 FAKE_CWD="$_t/gone"
tell k7
check "exits 0 (settled)" 'test "$_rc" = 0'
check "pinged once" 'test "$(grep -c . "$FAKE/pinged")" = 1'
check "no revive gated" '! grep -q "^gate" "$FAKE/slot" 2>/dev/null'
check "no claude-pane open" '! grep -q "^open" "$FAKE/pane"'
check "ping recorded" 'told ping:k7'
tell k7
check "retry exits 0" 'test "$_rc" = 0'
check "still one ping" 'test "$(grep -c . "$FAKE/pinged")" = 1'

echo "== 8. sid's chat cwd unknown, pending run"
fresh; FAKE_CWD=""; tell k8
check "exits 0 (settled)" 'test "$_rc" = 0'
check "pinged" 'test -s "$FAKE/pinged"'

echo "== 9. worktree gone, sid's cwd there, pending run"
fresh; FAKE_CWD="$_t"
_w0="$_w"; _w="$_t/repo/.worktrees/gone"; tell k9; _w="$_w0"
check "exits 0 (settled)" 'test "$_rc" = 0'
check "pinged" 'test -s "$FAKE/pinged"'
check "no revive gated" '! grep -q "^gate" "$FAKE/slot" 2>/dev/null'

echo "== 10. sid's chat cwd there, pending run"
fresh; FAKE_CWD="$_w"; tell k10
check "exits 1 (still pending)" 'test "$_rc" = 1'
check "revive gated" 'grep -q "^gate tell revive:$_gone -- " "$FAKE/slot"'
check "not pinged" 'test ! -s "$FAKE/pinged"'
unset WT_TELL_SID RUN_SLOT_PENDING FAKE_CWD

# RAS-111: the sid's chat was handed on (claude-fresh); claude-pane
# finds its successor's pane, and the tell goes to the chat running
# there, not the old sid.
_old=cccccccc-0000-0000-0000-000000000000
_pn="$(tmux display-message -p -t "=w:cli" '#{pane_id}')"
echo "== 11. sid handed on, successor runs in a pane"
fresh; status busy; export WT_TELL_SID="$_old" FAKE_PANE="$_pn"; tell k11
check "exits 0" 'test "$_rc" = 0'
check "claude-msg got the running chat, not the old sid" \
  'test "$(cat "$FAKE/msg")" = "$_sid|hello k11"'
check "sent to the running chat" \
  'grep -q "^$_w	k11	$_sid	" "$LOCAL_CONFIG/wt-tell-sent"'

echo "== 12. pending run, gate refuses (75)"
fresh; status idle; export RUN_SLOT_PENDING=1 FAKE_GATE_RC=75; tell k12
check "exits 1 (still pending)" 'test "$_rc" = 1'
check "claude-msg not called" 'test ! -s "$FAKE/msg"'
check "wt-told not written" 'test ! -s "$LOCAL_CONFIG/wt-told"'
unset WT_TELL_SID RUN_SLOT_PENDING FAKE_PANE
FAKE_GATE_RC=0

# RAS-140: taken by the socket is not read. The chat's transcript
# names the msg id once it reads it; --settle tells it then.
_tr="$CLAUDE_CONFIG_DIR/projects/p/$_sid.jsonl"
mkdir -p "$(dirname "$_tr")"
readit() {
  printf '{"type":"user","origin":{"kind":"peer","msg_id":"%s"}}\n' "$1" \
    >> "$_tr"
}
answer() { echo '{"type":"assistant"}' >> "$_tr"; }
settle() { wt-tell --settle; }
age() { # the sent rows, $1 seconds older
  awk -F '\t' -v d="$1" 'BEGIN { OFS = "\t" } { $5 -= d; print }' \
    "$LOCAL_CONFIG/wt-tell-sent" > "$_t/aged"
  mv "$_t/aged" "$LOCAL_CONFIG/wt-tell-sent"
}
export FAKE_PANE="$_pn"

echo "== 13. read: settle tells it, ends its w8"
fresh; rm -f "$_tr"; status busy
printf 'w\tb/w\t2000-01-01T00:00\tCI\t100\n' \
  > "$LOCAL_CONFIG/worktrees/repo.waiting"
tell w8:w:100
check "sent" 'sent w8:w:100'
check "w8 still open" 'test -s "$LOCAL_CONFIG/worktrees/repo.waiting"'
settle
check "unread: still pending" 'sent w8:w:100 && ! told w8:w:100'
readit mid-1; settle
check "read, not answered: still pending" \
  'sent w8:w:100 && ! told w8:w:100'
answer; settle
check "answered: told" 'told w8:w:100'
check "row gone" '! sent w8:w:100'
check "w8 ended" 'test ! -s "$LOCAL_CONFIG/worktrees/repo.waiting"'
tell w8:w:100
check "no second message" 'test "$(grep -c . "$FAKE/msg")" = 1'
rm -f "$LOCAL_CONFIG/worktrees/repo.waiting"

echo "== 14. unread 10 min in a waiting chat: one stuck ping"
fresh; rm -f "$_tr"; status waiting; tell k14; age 700; settle
check "pinged tell stuck" 'grep -q "tell stuck in $_pn: k14" "$FAKE/pinged"'
check "still pending" 'sent k14'
settle
check "once" 'test "$(grep -c . "$FAKE/pinged")" = 1'

echo "== 15. unread 10 min in a busy chat: no ping"
fresh; rm -f "$_tr"; status busy; tell k15; age 700; settle
check "not pinged" 'test ! -s "$FAKE/pinged"'
check "still pending" 'sent k15'

echo "== 16. chat runs nowhere unanswered: row dropped, told again"
fresh; rm -f "$_tr"; status busy; tell k16; readit mid-1
FAKE_PANE=""; settle
check "row dropped, not told, its slot freed" \
  '! sent k16 && ! told k16 && grep -q "^ended tell:w:k16" "$FAKE/slot"'
FAKE_PANE="$_pn"; tell k16
check "sent again" 'test "$(grep -c . "$FAKE/msg")" = 2 && sent k16'
fresh; rm -f "$_tr"; status idle; tell k16; readit mid-1; age 61; settle
check "read, its turn over with no answer: told" 'told k16'
fresh; rm -f "$_tr"; status busy; tell k16; age 5
printf '{"pid":4242,"sessionId":"%s","status":"busy","startedAt":%s000}\n' \
  "$_sid" "$(date +%s)" > "$CLAUDE_CONFIG_DIR/sessions/4242.json"
settle
check "resumed since, unread: row dropped, told again" '! sent k16'
fresh; rm -f "$_tr"; status busy
RUN_SLOT_PENDING=1 RUN_SLOT_EXPIRED=1 wt-tell "$_w" k16 ping hi 2>/dev/null
check "pending 3 days: a ping, not sent" \
  'grep -q "not delivered: it waited 3 days" "$FAKE/pinged" && ! sent k16'

echo "== 17. Remote Control dialog: checked before the tell"
fresh; rm -f "$_tr"; status busy; export FAKE_DIALOG=1; tell k17
check "dialog checked, then claude-msg" \
  'test "$(head -2 "$FAKE/order" | tr "\n" " ")" = "dialog $_pn claude-msg "'
unset FAKE_DIALOG FAKE_PANE

# RAS-150: a tell to a gone worktree was silent: exit 1, no word why,
# and one that died queued told nobody but my (empty) ping.
_w0="$_w"; _w="$_t/repo/.worktrees/gone"
echo "== 18. worktree gone, no session"
fresh; tell k18
check "exits 1" 'test "$_rc" = 1'
check "stderr names the gone worktree" \
  'grep -q "not delivered to gone (k18): its worktree $_w is gone" "$_t/err"'
check "pinged me once" 'test "$(grep -c . "$FAKE/pinged")" = 1'
_out="$(wt-tell "$_w" k18 "" "hi" 2>"$_t/err")"; _rc=$?
check "retry still exits 1 and says why" \
  'test "$_rc" = 1 && grep -q "is gone" "$_t/err"'

echo "== 19. empty <ping>: no empty ping"
fresh; _out="$(wt-tell "$_w" k19 "" "hi" 2>"$_t/err")"; _rc=$?
check "exits 1" 'test "$_rc" = 1'
check "not pinged" 'test ! -s "$FAKE/pinged"'
check "stderr says why" 'grep -q "is gone" "$_t/err"'

echo "== 20. queued, then its worktree went: the sender is told"
fresh; RUN_SLOT_PENDING=1 WT_TELL_FROM=%77 tell k20
check "exits 0 (settled)" 'test "$_rc" = 0'
check "the sender's chat is told it wasn't delivered" \
  'grep -q "^$_sid|Your wt-tell k20 to gone, queued earlier, was not delivered: its worktree $_w is gone" "$FAKE/msg"'
check "via the sender's pane" 'grep -qx "of %77" "$FAKE/pane"'
RUN_SLOT_PENDING=1 WT_TELL_FROM=%77 tell k20
check "once" 'test "$(grep -c . "$FAKE/msg")" = 1'

echo "== 21. queued without a sender (wt-sync): no sender to tell"
fresh; RUN_SLOT_PENDING=1 WT_TELL_FROM= TMUX_PANE=%5 tell k21
check "exits 0 (settled)" 'test "$_rc" = 0'
check "nobody messaged" 'test ! -s "$FAKE/msg"'
_w="$_w0"

# 12-09: run-slot pumps each delivered one pending tell at once, and
# all ten runs passed the key checks before any recorded its send.
echo "== 22. one key, five runs at once: one message"
fresh; status busy; export FAKE_PANE="$_pn" FAKE_MSG_SLEEP=0.3
for _i in 1 2 3 4 5; do
  RUN_SLOT_PENDING=1 wt-tell "$_w" k22 "ping" "hello k22" \
    >/dev/null 2>>"$_t/err22" &
done
wait
check "one message" 'test "$(grep -c . "$FAKE/msg")" = 1'
check "one sent row" \
  'test "$(grep -c "^$_w	k22	" "$LOCAL_CONFIG/wt-tell-sent")" = 1'
unset FAKE_PANE FAKE_MSG_SLEEP

echo "== 23. a head child: its queued landing note rides along"
fresh; status busy
printf '#!/bin/sh\necho "$*" >> "$FAKE/hs"; echo "land it (rerere)"\n' \
  > "$FAKE/head-status"
chmod +x "$FAKE/head-status"
tell k23
check "no child: no note asked for" \
  'test "$(cat "$FAKE/msg")" = "$_sid|hello k23" && test ! -e "$FAKE/hs"'
printf 'w\n' > "$LOCAL_CONFIG/worktrees/repo.children"
fresh; tell k24
check "a child: the note ends the prompt, asked for its chat" \
  'test "$(cat "$FAKE/msg")" = "$_sid|hello k24 Also: land it (rerere)" &&
   grep -q "^note --chat $_sid $_w$" "$FAKE/hs"'
rm "$FAKE/head-status" "$LOCAL_CONFIG/worktrees/repo.children"

exit "$_fail"
