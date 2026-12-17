#!/bin/sh
#
# tests/wt-tell-bad-session.sh [BIN] — RAS-159: Claude Code left
# junk after a session record's JSON ('}}', exp-1912's 4494.json on
# 12-07), and every tell to that chat failed in claude-msg, silently.
# Drives such a record through the real wt-tell and claude-msg to an
# idle and to a busy chat: a fake chat (a python socket that logs what
# it takes) owns the record; claude-pane, run-slot and notify are
# logging fakes; LOCAL_CONFIG and CLAUDE_CONFIG_DIR are a temp dir.
# Also run-slot's sessions() reads the record. BIN defaults to this
# checkout's bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/wtbs.XXXX)"
unset TMUX TMUX_PANE WT_TELL_SID WT_TELL_NO_REVIVE RUN_SLOT_PENDING \
  WT_TELL_FROM
export TMUX_TMPDIR="$_t/s" LOCAL_CONFIG="$_t/cfg" \
  CLAUDE_CONFIG_DIR="$_t/cc" FAKE="$_t/fake"
_cpid=""
cleanup() {
  test -z "$_cpid" || { kill "$_cpid"; wait "$_cpid"; } 2>/dev/null
  tmux kill-server 2>/dev/null
  rm -rf "$_t"
}
test -n "${KEEP:-}" || trap cleanup EXIT
mkdir -p "$TMUX_TMPDIR" "$LOCAL_CONFIG/worktrees" \
  "$CLAUDE_CONFIG_DIR/sessions" "$FAKE"
export PATH="$FAKE:$_bin:$PATH"
_fail=0
ok() { echo "ok   $1"; }
no() { echo "FAIL $1"; _fail=1; }
check() { if eval "$2"; then ok "$1"; else no "$1"; fi; }

_sid=bbbbbbbb-0000-0000-0000-000000000000
cat > "$FAKE/claude-pane" <<EOF
#!/bin/sh
case "\$1" in of) echo $_sid ;; runs) ;; *) exit 1 ;; esac
EOF
printf '#!/bin/sh\nexit 1\n' > "$FAKE/claude-rc-dialog"
cat > "$FAKE/run-slot" <<'EOF'
#!/bin/sh
echo "$*" >> "$FAKE/slot"
exit 0
EOF
printf '#!/bin/sh\n' > "$FAKE/notif"
printf '#!/bin/sh\necho "$*" >> "$FAKE/pinged"\n' > "$FAKE/notify"
chmod +x "$FAKE"/*

# The chat: a socket that logs each message it takes.
_sock="$_t/c.sock"
python3 -c '
import json, os, socket, sys
s = socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); s.listen(5)
while True:
    c, _ = s.accept(); b = b""
    while True:
        d = c.recv(65536)
        if not d: break
        b += d
    c.close()
    with open(sys.argv[2], "a") as f:
        for l in b.decode().splitlines():
            m = json.loads(l)
            if m.get("type") == "user": f.write(m["session_id"] + "\n")
' "$_sock" "$FAKE/msg" &
_cpid=$!
sleep 0.5

# record STATUS [SOCKET]: the chat's record, '}}' at its end.
record() {
  printf '{"pid":%s,"sessionId":"%s","status":"%s","messagingSocketPath":"%s"}}' \
    "$_cpid" "$_sid" "$1" "${2:-$_sock}" \
    > "$CLAUDE_CONFIG_DIR/sessions/$_cpid.json"
}
fresh() {
  rm -f "$LOCAL_CONFIG/wt-told" "$LOCAL_CONFIG/wt-tell-sent" "$FAKE/msg" \
    "$FAKE/slot" "$FAKE/pinged"
}
tell() {
  _out="$(wt-tell "$_w" "$1" "ping $1" "hello $1" 2>"$_t/err")"
  _rc=$?
}
sent() { grep -q "^$_w	$1	" "$LOCAL_CONFIG/wt-tell-sent" 2>/dev/null; }
gated() { grep -q '^gate tell ' "$FAKE/slot" 2>/dev/null; }

# A pane that isn't a shell: the chat runs there.
_w="$_t/repo/.worktrees/w"
mkdir -p "$_w"
tmux new-session -d -s w -n cli "exec sleep 600"
sleep 0.3

echo "== 1. idle chat, '}}' after its record"
fresh; record idle; tell k1
check "exits 0" 'test "$_rc" = 0'
check "waited its turn (idle)" 'gated'
check "the chat took it" 'grep -qx "$_sid" "$FAKE/msg" 2>/dev/null'
check "sent, pending its read" 'sent k1'
check "nobody pinged" 'test ! -s "$FAKE/pinged"'

echo "== 2. busy chat, '}}' after its record"
fresh; record busy; tell k2
check "exits 0" 'test "$_rc" = 0'
check "read as busy: no run-slot gate" '! gated'
check "the chat took it" 'grep -qx "$_sid" "$FAKE/msg" 2>/dev/null'
check "sent" 'sent k2'

echo "== 3. another chat's bad record hides no busy one"
fresh; record busy
printf '{"sessionId":"x","status":"idle"}}' \
  > "$CLAUDE_CONFIG_DIR/sessions/1.json"
mv "$CLAUDE_CONFIG_DIR/sessions/$_cpid.json" \
  "$CLAUDE_CONFIG_DIR/sessions/$_cpid.tmp"
printf '{"pid":%s,"sessionId":"%s","status":"busy","messagingSocketPath":"%s"}' \
  "$_cpid" "$_sid" "$_sock" > "$CLAUDE_CONFIG_DIR/sessions/$_cpid.json"
rm -f "$CLAUDE_CONFIG_DIR/sessions/$_cpid.tmp"
tell k3
check "read as busy: no run-slot gate" '! gated'
check "the chat took it" 'grep -qx "$_sid" "$FAKE/msg" 2>/dev/null'
rm -f "$CLAUDE_CONFIG_DIR/sessions/1.json"

echo "== 4. run-slot reads the record"
record busy
check "sessions() keeps its first object" \
  'python3 -c "
import importlib.machinery as m, sys
r = m.SourceFileLoader(\"rs\", sys.argv[1]).load_module()
sys.exit(not any(s[\"sessionId\"] == sys.argv[2] for s in r.sessions()))
" "$_bin/run-slot" "$_sid"'

echo "== 5. its socket refuses: not delivered, loudly, once"
fresh; record busy "$_t/nothing.sock"; tell k5
check "exits 0: nobody retries" 'test "$_rc" = 0'
check "not sent" '! sent k5'
check "stderr names the chat" \
  'grep -q "could not hand it to chat $_sid" "$_t/err"'
check "pinged me, naming the chat" \
  'grep -q "ping k5: not delivered: .*chat $_sid" "$FAKE/pinged"'
tell k5
check "once" 'test "$(grep -c . "$FAKE/pinged")" = 1'

echo "== 6. it refuses, started a minute ago: pends, no ping"
fresh; printf \
  '{"pid":%s,"sessionId":"%s","status":"busy","startedAt":%s000,"messagingSocketPath":"%s"}' \
  "$_cpid" "$_sid" "$(($(date +%s) - 60))" "$_t/nothing.sock" \
  > "$CLAUDE_CONFIG_DIR/sessions/$_cpid.json"
tell k6
check "pends" 'grep -q "^pend tell:w:k6 -- " "$FAKE/slot"'
check "no ping, not sent" 'test ! -s "$FAKE/pinged" && ! sent k6'

exit "$_fail"
