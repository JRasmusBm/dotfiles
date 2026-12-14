#!/bin/sh
#
# tests/claude-fresh.sh [BIN] — scenarios for bin/claude-fresh (resume
# brings a chat back whole, `hand` moves it to a fresh, briefed one,
# `move` moves it whole into another pane and directory)
# and the claude-pane lookups that follow its successors. Fake
# transcripts in a temp CLAUDE_CONFIG_DIR; `hand` runs against a
# throwaway tmux server whose pane fakes Claude's idle prompt. Nothing
# real is touched. BIN defaults to this checkout's bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/cft.XXXX)"
unset TMUX TMUX_PANE
export TMUX_TMPDIR="$_t/s" LOCAL_CONFIG="$_t/cfg" \
  CLAUDE_CONFIG_DIR="$_t/cc" CLAUDE_FRESH_POLL=0.2
test -n "${KEEP:-}" || trap 'tmux kill-server 2>/dev/null; rm -rf "$_t"' EXIT
mkdir -p "$TMUX_TMPDIR" "$LOCAL_CONFIG" "$CLAUDE_CONFIG_DIR/sessions" \
  "$_t/fake"
export PATH="$_t/fake:$_root/shims:$_bin:$PATH"
_fail=0
ok() { echo "ok   $1"; }
no() { echo "FAIL $1"; _fail=1; }
check() { if eval "$2"; then ok "$1"; else no "$1"; fi; }

# A transcript for sid $1 in dir $2 whose last turn had $3 tokens.
chat() {
  _d="$CLAUDE_CONFIG_DIR/projects/$(printf '%s' "$2" | sed 's|[^A-Za-z0-9]|-|g')"
  mkdir -p "$_d"
  cat > "$_d/$1.jsonl" <<EOF
{"type":"user","cwd":"$2","message":{"role":"user","content":"please fix the thing"}}
{"type":"assistant","cwd":"$2","message":{"content":[{"type":"text","text":"Fixed it. Is the design right?"}],"usage":{"input_tokens":10,"cache_read_input_tokens":$3,"cache_creation_input_tokens":0}}}
{"type":"user","cwd":"$2","message":{"role":"user","content":[{"type":"tool_result","content":"x"}]}}
EOF
}

_w="$_t/repo/.worktrees/small"
mkdir -p "$_w" "$_t/repo/.worktrees/big"
_w="$(cd "$_w" && pwd -P)" _big="$(cd "$_t/repo/.worktrees/big" && pwd -P)"
chat 11111111-0000-0000-0000-000000000000 "$_w" 90000
chat 22222222-0000-0000-0000-000000000000 "$_big" 160000

echo "== resume"
_a="$(claude-fresh resume 11111111-0000-0000-0000-000000000000)"
check "a small chat resumes whole" \
  'test "$_a" = "--resume 11111111-0000-0000-0000-000000000000"'
_a="$(claude-fresh resume - "$_w")"
check "- finds the directory's latest chat" \
  'test "$_a" = "--resume 11111111-0000-0000-0000-000000000000"'
_a="$(claude-fresh resume - "$_t")"
check "- with no chat there continues as before" 'test "$_a" = --continue'
check "a big chat resumes whole too" \
  'test "$(claude-fresh resume 22222222-0000-0000-0000-000000000000)" \
    = "--resume 22222222-0000-0000-0000-000000000000"'
_f="$_t/brief.md"
claude-fresh brief 22222222-0000-0000-0000-000000000000 > "$_f"
check "its brief names the old chat, quotes its last prompt and message" \
  'grep -q "claude-log -p 22222222" "$_f" && grep -q "> please fix the thing" "$_f" \
     && grep -q "> Fixed it. Is the design right?" "$_f"'
check "the brief skips tool results as prompts" '! grep -q "> x$" "$_f"'
check "its context shows in the brief" 'grep -q "160k" "$_f"'
check "ctx reads the last turn" \
  'test "$(claude-fresh ctx 11111111-0000-0000-0000-000000000000)" = 90010'
printf '%s\t%s\t%s\n' 0 11111111-0000-0000-0000-000000000000 \
  44444444 >> "$LOCAL_CONFIG/claude-successors"
_n1="$(claude-fresh next 11111111-0000-0000-0000-000000000000)"
printf '%s\t%s\t%s\n' 0 "$_n1" 33333333 >> "$LOCAL_CONFIG/claude-successors"
chat 44444444 "$_w" 1000
chat 33333333 "$_big" 1000
check "next follows a chain of successors" \
  'test "$(claude-fresh next 11111111-0000-0000-0000-000000000000)" = 33333333'
# RAS-111: a successor with no transcript never started (af828140 was
# handed to 8f21f7be, which never ran): the chain stops before it.
printf '%s\t%s\t%s\n' 0 33333333 55555555 >> "$LOCAL_CONFIG/claude-successors"
check "next stops before a successor that never started" \
  'test "$(claude-fresh next 11111111-0000-0000-0000-000000000000)" = 33333333'
chat af828140 "$_w" 1000
printf '%s\t%s\t%s\n' 0 af828140 8f21f7be >> "$LOCAL_CONFIG/claude-successors"
check "next of a chat handed to one that never started is itself" \
  'test "$(claude-fresh next af828140)" = af828140'

echo "== claude-pane follows successors"
check "a replaced chat's cwd is its successor's" \
  'test "$(claude-pane cwd 11111111-0000-0000-0000-000000000000)" = "$_big"'

echo "== hand"
# A pane whose command reads as `claude` (a tiny binary of that name
# running a script under sh: a copied shell won't start on macOS):
# shows an idle prompt, logs what is typed to $GOT, and after `/clear`
# writes a new session id.
printf '%s\n' '#include <unistd.h>' '#include <sys/wait.h>' \
  'int main(int c, char **v) { int s; pid_t p = fork();' \
  '  if (!p) { execv("/bin/sh", v); return 127; }' \
  '  waitpid(p, &s, 0); return 0; }' > "$_t/fake/c.c"
cc -o "$_t/fake/claude" "$_t/fake/c.c" || { echo "FAIL no cc"; exit 1; }
cat > "$_t/fake/claude.sh" <<'EOF'
#!/bin/sh
_sid="$1" _f="$CLAUDE_CONFIG_DIR/sessions/$$.json"
_pane="$TMUX_PANE"
w() { printf '{"sessionId":"%s","cwd":"%s","tmux":"t:@1.%s"}\n' \
  "$1" "$PWD" "$_pane" > "$_f"; }
w "$_sid"
p() { printf '\033[2J\033[H❯ \n-- INSERT --\n'; }
p
stty -echo 2>/dev/null
while IFS= read -r l; do
  echo "$l" >> "$GOT"
  case "$l" in /clear) _sid="cleared-$_sid"; w "$_sid" ;;
    /exit) rm -f "$_f"; exit 0 ;; esac
  printf '\033[2J\033[Hworking\n'
  case "$l" in busy) sleep 5 ;; *) sleep 0.3 ;; esac
  p
done
EOF
export GOT="$_t/got"
tmux new-session -d -s t -x 120 -y 30 "PATH='$PATH' GOT='$GOT' \
  CLAUDE_CONFIG_DIR='$CLAUDE_CONFIG_DIR' exec claude '$_t/fake/claude.sh' old-sid"
_p="$(tmux display-message -p -t t '#{pane_id}')"
sleep 1
check "the fake pane reads as an idle Claude" 'claude-pane-idle "$_p"'
check "claude-pane of finds its chat" 'test "$(claude-pane of "$_p")" = old-sid'
_out="$(printf 'Phase 2 of ABC-1: run the rd skill.\n' \
  | claude-fresh hand "$_p")"
check "hand returns at once, naming the brief" \
  'case "$_out" in "handing off after this turn: "*old-sid.md) true ;; *) false ;; esac'
_i=0
while test "$_i" -lt 50 && test "$(cat "$GOT" 2>/dev/null | grep -c .)" -lt 2; do
  sleep 0.2; _i=$((_i + 1))
done
check "it types /clear, then the read-your-brief prompt" \
  'test "$(sed -n 1p "$GOT")" = /clear \
     && sed -n 2p "$GOT" | grep -q "^Read .*/briefs/old-sid.md: it is your brief"'
check "the brief holds what was piped in" \
  'grep -q "run the rd skill" "$LOCAL_CONFIG/briefs/old-sid.md"'
check "the cleared chat is the old one's successor" \
  'test "$(claude-fresh next old-sid)" = cleared-old-sid'
check "claude-pane finds the old id in the same pane" \
  'test "$(claude-pane old-sid)" = "$_p"'

echo "== hand waits for the turn to end"
: > "$GOT"
tmux send-keys -t "$_p" busy Enter
sleep 0.5
printf 'later\n' | claude-fresh hand "$_p" >/dev/null
sleep 1
check "nothing is typed while its turn runs" '! grep -q /clear "$GOT"'
_i=0
while test "$_i" -lt 75 && ! grep -q /clear "$GOT"; do
  sleep 0.2; _i=$((_i + 1))
done
check "then it hands off" 'grep -q /clear "$GOT"'

echo "== move"
# The chat in a main checkout's pane moves into a unit's shell pane
# (wt fix|feat --here, RAS-219). There, `claude` and run-slot are
# stubs that log what they were run with.
mkdir -p "$_t/unit-bin" "$_t/main"
printf '#!/bin/sh\necho "claude $*" >> "%s"\n' "$_t/resumed" \
  > "$_t/unit-bin/claude"
printf '#!/bin/sh\necho "run-slot $*" >> "%s"\n' "$_t/resumed" \
  > "$_t/unit-bin/run-slot"
chmod +x "$_t/unit-bin/claude" "$_t/unit-bin/run-slot"
_main="$(cd "$_t/main" && pwd -P)"
chat mover-sid "$_main" 1000
_mpj="$CLAUDE_CONFIG_DIR/projects/$(printf '%s' "$_main" \
  | sed 's|[^A-Za-z0-9]|-|g')"
mkdir -p "$_mpj/mover-sid/subagents"
: > "$GOT"
tmux new-session -d -s m -x 120 -y 30 -c "$_main" "PATH='$PATH' \
  GOT='$GOT' CLAUDE_CONFIG_DIR='$CLAUDE_CONFIG_DIR' \
  claude '$_t/fake/claude.sh' mover-sid; exec /bin/sh"
_mp="$(tmux display-message -p -t m '#{pane_id}')"
tmux new-session -d -s small -x 120 -y 30 -c "$_w" \
  "PATH='$_t/unit-bin:$PATH' exec /bin/sh"
tmux new-window -d -t small: -n cli -c "$_w" \
  "PATH='$_t/unit-bin:$PATH' exec /bin/sh"
sleep 1
tmux send-keys -t "$_mp" busy Enter
sleep 0.5
_out="$(claude-fresh move "$_mp" "$_w" small:cli "you are now small")"
check "move returns at once" \
  'case "$_out" in "moving mover-sid to =small:cli"*) true ;; *) false ;; esac'
sleep 1
check "nothing moves while its turn runs" \
  '! grep -q /exit "$GOT" && test ! -s "$_t/resumed"'
_i=0
while test "$_i" -lt 75 \
  && ! grep -qs "claude --resume" "$_t/resumed"; do
  sleep 0.2; _i=$((_i + 1))
done
check "then it exits the chat there: its pane is a shell" \
  'grep -qx /exit "$GOT" && test -z "$(claude-pane of "$_mp")"'
_wp="$CLAUDE_CONFIG_DIR/projects/$(printf '%s' "$_w" \
  | sed 's|[^A-Za-z0-9]|-|g')"
check "its transcript and side folder move to the unit's project" \
  'test -f "$_wp/mover-sid.jsonl" && test -d "$_wp/mover-sid/subagents" \
     && test ! -e "$_mpj/mover-sid.jsonl"'
check "the unit's pane waits its run-slot turn, then resumes the chat" \
  'test "$(sed -n 1p "$_t/resumed")" = "run-slot wait start new:small" \
     && test "$(sed -n 2p "$_t/resumed")" \
       = "claude --resume mover-sid you are now small"'

printf '{"type":"user","cwd":"%s"}\n' "$_w" >> "$_wp/mover-sid.jsonl"
check "once it ran there, claude-pane cwd says the unit" \
  'test "$(claude-pane cwd mover-sid)" = "$_w"'

check "a bash cd elsewhere later does not change it" \
  'printf "{\"type\":\"user\",\"cwd\":\"%s/sub\"}\n" "$_w" \
     >> "$_wp/mover-sid.jsonl" && test "$(claude-pane cwd mover-sid)" = "$_w"'

echo "== move pings when it can't"
printf '#!/bin/sh\necho "notify $*" >> "%s"\n' "$_t/pinged" > "$_t/fake/notify"
chmod +x "$_t/fake/notify"
chat stuck-sid "$_main" 1000
tmux new-session -d -s m2 -x 120 -y 30 -c "$_main" "PATH='$PATH' \
  GOT='$GOT' CLAUDE_CONFIG_DIR='$CLAUDE_CONFIG_DIR' \
  claude '$_t/fake/claude.sh' stuck-sid; exec /bin/sh"
_mp2="$(tmux display-message -p -t m2 '#{pane_id}')"
tmux new-window -d -t small: -n vim "exec sleep 600"
sleep 1
claude-fresh move "$_mp2" "$_w" small:vim x >/dev/null
_i=0
while test "$_i" -lt 50 && test ! -s "$_t/pinged"; do
  sleep 0.2; _i=$((_i + 1))
done
check "a unit pane that is no shell: it pings, the chat stays" \
  'grep -q "notify small chat stuck-sid did not move" "$_t/pinged" \
     && test "$(claude-pane of "$_mp2")" = stuck-sid'

echo "== move refuses a pane with no chat"
check "move fails at once on a shell pane" \
  '! claude-fresh move "$_mp" "$_w" small:cli x 2>/dev/null'

test "$_fail" = 0 && echo "all passed" || { echo "FAILED"; exit 1; }
