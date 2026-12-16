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
# shows its prompt and what is typed in it, logs what is sent to $GOT,
# and after `/clear` writes a new session id. As the real one, it takes
# a long burst of keys for a paste, its Enter a newline. `cut` is a turn he
# interrupts; $GOT.stay makes it ignore `/exit`.
printf '%s\n' '#include <unistd.h>' '#include <sys/wait.h>' \
  'int main(int c, char **v) { int s; pid_t p = fork();' \
  '  if (!p) { execv("/bin/sh", v); return 127; }' \
  '  waitpid(p, &s, 0); return 0; }' > "$_t/fake/c.c"
cc -o "$_t/fake/claude" "$_t/fake/c.c" || { echo "FAIL no cc"; exit 1; }
cat > "$_t/fake/claude.sh" <<'EOF'
exec python3 "${0%.sh}.py" "$1"
EOF
cat > "$_t/fake/claude.py" <<'EOF'
import glob, json, os, sys, time, tty
sid, cc = sys.argv[1], os.environ['CLAUDE_CONFIG_DIR']
f = f'{cc}/sessions/{os.getpid()}.json'
def w(status='idle'):
    with open(f, 'w') as h:
        json.dump({'sessionId': sid, 'status': status, 'cwd': os.getcwd(),
                   'tmux': 't:@1.' + os.environ['TMUX_PANE']}, h)
def show(s):
    os.write(1, ('\033[2J\033[H' + s).encode())
def record(kind, text):
    for p in glob.glob(f'{cc}/projects/*/{sid}.jsonl'):
        with open(p, 'a') as h:
            h.write(json.dumps({'type': kind, 'message': {'content': [
                {'type': 'text', 'text': text}]}}) + '\n')
def keys():
    while True:
        s = os.read(0, 4096).decode(errors='replace')
        while '\033[200~' in s and '\033[201~' not in s:
            s += os.read(0, 4096).decode(errors='replace')
        if '\033[200~' in s:
            a, s = s.split('\033[200~', 1)
            paste, s = s.split('\033[201~', 1)
            yield from a
            yield paste.replace('\r', ' ')
        elif len(s) > 60:
            yield s.replace('\r', ' ')
            continue
        yield from s
w()
tty.setraw(0)
os.write(1, b'\033[?2004h')
draft = ''
typed = keys()
while True:
    show(f'❯ {draft}\r\n-- INSERT --\r\n')
    c = next(typed)
    if c == '\x15':
        draft = ''
    elif c != '\r':
        draft += c
    else:
        line, draft = draft, ''
        with open(os.environ['GOT'], 'a') as h:
            h.write(line + '\n')
        if line == '/clear':
            sid = 'cleared-' + sid
            w()
        elif line == '/exit' and not os.path.exists(
                os.environ['GOT'] + '.stay'):
            os.remove(f)
            break
        w('busy')
        show('working\r\n')
        time.sleep(5 if line == 'busy' else 0.3)
        if line == 'cut':
            record('user', '[Request interrupted by user]')
        elif line[:1] != '/':
            record('assistant', 'done')
        w()
EOF
export GOT="$_t/got"
printf '#!/bin/sh\necho "notify $*" >> "%s"\n' "$_t/pinged" > "$_t/fake/notify"
chmod +x "$_t/fake/notify"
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
       = "claude --resume mover-sid"'

printf '{"type":"user","cwd":"%s"}\n' "$_w" >> "$_wp/mover-sid.jsonl"
check "once it ran there, claude-pane cwd says the unit" \
  'test "$(claude-pane cwd mover-sid)" = "$_w"'

check "a bash cd elsewhere later does not change it" \
  'printf "{\"type\":\"user\",\"cwd\":\"%s/sub\"}\n" "$_w" \
     >> "$_wp/mover-sid.jsonl" && test "$(claude-pane cwd mover-sid)" = "$_w"'

echo "== he types while it acts"
# His keys come through a client: a second tmux server's pane attaches
# to the first. claude-pane-idle says yes twice before the keys go (the
# turn ended; the last look): right after the second, it types $_t/race
# as him, the gap RAS-289 fell into.
_him() { TMUX_TMPDIR="$_t/s2" tmux send-keys -t him "$@"; }
cat > "$_t/fake/claude-pane-idle" <<EOF
#!/bin/sh
"$_bin/claude-pane-idle" "\$@" || exit 1
test "\$1" = "\$(cat "$_t/race.pane" 2>/dev/null)" || exit 0
if test -s "$_t/race" && test ! -e "$_t/race.1"; then
  : > "$_t/race.1"
elif test -s "$_t/race"; then
  _k="\$(cat "$_t/race")"
  rm "$_t/race" "$_t/race.1"
  TMUX_TMPDIR="$_t/s2" tmux send-keys -t him -l "\$_k"
  sleep 0.1
fi
EOF
chmod +x "$_t/fake/claude-pane-idle"
mkdir -p "$_t/s2"
# until SECS CONDITION
until_() {
  _i=0
  while test "$_i" -lt $(($1 * 5)) && ! eval "$2"; do
    sleep 0.2; _i=$((_i + 1))
  done
  eval "$2"
}
# A chat $1 in its own session, with him looking at it.
him_on() {
  : > "$GOT"
  : > "$_t/resumed"
  rm -f "$_wp/$1.jsonl"
  chat "$1" "$_main" 1000
  tmux new-session -d -s "$1" -x 120 -y 30 -c "$_main" "PATH='$PATH' \
    GOT='$GOT' CLAUDE_CONFIG_DIR='$CLAUDE_CONFIG_DIR' \
    claude '$_t/fake/claude.sh' $1; exec /bin/sh"
  _hp="$(tmux display-message -p -t "$1" '#{pane_id}')"
  echo "$_hp" > "$_t/race.pane"
  TMUX_TMPDIR="$_t/s2" tmux kill-server 2>/dev/null
  TMUX_TMPDIR="$_t/s2" tmux new-session -d -s him -x 120 -y 31 \
    "env -u TMUX TMUX_TMPDIR='$TMUX_TMPDIR' tmux attach -t $1"
  sleep 3
}
trap 'test -n "${KEEP:-}" || { TMUX_TMPDIR="$_t/s2" tmux kill-server
  tmux kill-server; rm -rf "$_t"; } 2>/dev/null' EXIT
draft() { tmux capture-pane -p -t "$_hp" | grep -q "^❯ *$1\$"; }
moved() { grep -qs "claude --resume $1" "$_t/resumed"; }
# The unit's claude reads a line, as the real one reads what was typed
# before it started.
cat > "$_t/unit-bin/claude" <<EOF
#!/bin/sh
echo "claude \$*" >> "$_t/resumed"
read -r l && echo "typed \$l" >> "$_t/resumed"
EOF

him_on race-sid
printf W > "$_t/race"
claude-fresh move "$_hp" "$_w" small:cli x >/dev/null
until_ 10 'test ! -e "$_t/race"'
sleep 4
check "a key right after the idle check: it stays, alone, in his prompt" \
  'draft W && test ! -s "$GOT" && test ! -s "$_t/resumed"'
_him C-u
sleep 4
check "he deletes it: still his, no move before a later turn" \
  'draft "" && test ! -s "$GOT"'
_him -l 'why?'; _him Enter
check "after that turn it moves" \
  'until_ 15 "moved race-sid" && test "$(cat "$GOT")" = "why?
/exit"'
check "he follows it" \
  'test "$(tmux list-clients -F "#{session_name}")" = small'
_him -l 'next idea'; _him Enter
check "what he types from then on lands in the moved chat" \
  'until_ 5 "grep -qx \"typed next idea\" \"$_t/resumed\""'

him_on cut-sid
_him -l cut; _him Enter
claude-fresh move "$_hp" "$_w" small:cli x >/dev/null
sleep 4
check "a turn he interrupts: no move" 'test "$(cat "$GOT")" = cut'
_him -l go; _him Enter
check "after his next turn it moves" 'until_ 15 "moved cut-sid"'
_him Enter; until_ 5 'grep -q ^typed "$_t/resumed"'

him_on stay-sid
: > "$GOT.stay"
CLAUDE_FRESH_EXIT=1 claude-fresh move "$_hp" "$_w" small:cli x >/dev/null
until_ 10 'grep -q "did not exit" "$LOCAL_CONFIG/briefs/move.log"'
sleep 1
check "/exit does not take: he is back on the chat, nothing resumed" \
  'test "$(tmux list-clients -F "#{session_name}")" = stay-sid \
     && test ! -s "$_t/resumed"'
rm "$GOT.stay"
_him -l again; _him Enter
check "it tries again after a later turn" 'until_ 15 "moved stay-sid"'
_him Enter; until_ 5 'grep -q ^typed "$_t/resumed"'

him_on late-sid
: > "$GOT.stay"
CLAUDE_FRESH_EXIT=1 claude-fresh move "$_hp" "$_w" small:cli x >/dev/null
until_ 10 'grep -q "late-sid: did not exit" "$LOCAL_CONFIG/briefs/move.log"'
sleep 1
rm "$GOT.stay"
_him -l /exit; _him Enter
check "he exits it himself after that: it moves" \
  'until_ 15 "moved late-sid"'
sleep 1
check "its start is typed once" '! grep -q ^typed "$_t/resumed"'
tmux send-keys -t small:cli Enter
until_ 5 'grep -q ^typed "$_t/resumed"'

him_on hand-sid
printf H > "$_t/race"
printf 'go on\n' | claude-fresh hand "$_hp" >/dev/null
until_ 10 'test ! -e "$_t/race"'
sleep 4
check "hand: a key right after the idle check is left alone too" \
  'draft H && test ! -s "$GOT"'
_him Enter
check "hand: after that turn it clears and briefs" \
  'until_ 20 "grep -q ^Read \"$GOT\"" \
     && test "$(sed -n 1,2p "$GOT")" = "H
/clear"'

echo "== the pane it left closes once the chat runs in the unit"
# $_t/gate holds run-slot, as a full pool does; $_t/broken fails the
# start. The unit's claude is the fake one.
cat > "$_t/unit-bin/run-slot" <<EOF
#!/bin/sh
while test -e "$_t/gate"; do sleep 0.1; done
EOF
cat > "$_t/unit-bin/claude" <<EOF
#!/bin/sh
echo "claude \$*" >> "$_t/resumed"
test ! -e "$_t/broken" || exit 1
exec "$_t/fake/claude" "$_t/fake/claude.sh" "\$2"
EOF
pane() { tmux list-panes -a -F '#{pane_id}' | grep -qx "$1"; }
there() { test "$(claude-pane of "$(tmux display-message -p \
  -t small:cli '#{pane_id}')")" = "$1"; }
leave_() { tmux send-keys -t small:cli C-u; tmux send-keys -t small:cli \
  /exit Enter; until_ 5 '! there "$1"'; sleep 0.5; }

him_on close-sid
tmux new-window -d -t close-sid: "exec sleep 600"
: > "$_t/gate"
claude-fresh move "$_hp" "$_w" small:cli "you moved" >/dev/null
until_ 10 'test -z "$(claude-pane of "$_hp")"'
sleep 2
check "run-slot still holds the chat: the pane stays" 'pane "$_hp"'
rm "$_t/gate"
check "it runs in the unit: the pane closes, its window too" \
  'until_ 10 "there close-sid" && until_ 5 "! pane $_hp" \
     && test "$(tmux list-windows -t close-sid | grep -c .)" = 1'
check "the message is typed there, once" \
  'until_ 10 "grep -qx \"you moved\" \"$GOT\"" && sleep 1 \
     && test "$(grep -cx "you moved" "$GOT")" = 1'
check "he stays on the unit" \
  'test "$(tmux list-clients -F "#{session_name}")" = small'
leave_ close-sid

him_on back-sid
tmux split-window -d -t back-sid: "exec sleep 600"
: > "$_t/gate"
claude-fresh move "$_hp" "$_w" small:cli x >/dev/null
until_ 10 'test -z "$(claude-pane of "$_hp")"'
tmux switch-client -c "$(tmux list-clients -F '#{client_name}')" -t "$_hp"
rm "$_t/gate"
until_ 10 'there back-sid'
sleep 2
check "he went back to the pane: it stays while he looks" 'pane "$_hp"'
tmux select-pane -t "$_hp" -D
check "he looks away: it closes, the split beside it stays" \
  'until_ 5 "! pane $_hp" \
     && test "$(tmux list-panes -s -t back-sid | grep -c .)" = 1'
leave_ back-sid

him_on job-sid
tmux new-window -d -t job-sid: "exec sleep 600"
: > "$_t/gate"
claude-fresh move "$_hp" "$_w" small:cli x >/dev/null
until_ 10 'test -z "$(claude-pane of "$_hp")"'
tmux send-keys -t "$_hp" 'sleep 600 &' Enter
rm "$_t/gate"
until_ 10 'there job-sid'
sleep 2
check "its shell has a background job: the pane stays" 'pane "$_hp"'
tmux send-keys -t "$_hp" 'kill %1; wait' Enter
check "the job ends: it closes" 'until_ 5 "! pane $_hp"'
leave_ job-sid

him_on last-sid
claude-fresh move "$_hp" "$_w" small:cli x >/dev/null
until_ 10 'there last-sid'
sleep 2
check "its session's last pane stays" 'pane "$_hp"'
leave_ last-sid

him_on broken-sid
tmux new-window -d -t broken-sid: "exec sleep 600"
: > "$_t/broken"
: > "$_t/gate"
claude-fresh move "$_hp" "$_w" small:cli x >/dev/null
until_ 10 'test -z "$(claude-pane of "$_hp")"'
sleep 1
_him -l "touch $_t/ran"; _him Enter
sleep 0.5
rm "$_t/gate"
until_ 10 'moved broken-sid'
sleep 3
check "the start failed: the pane stays" 'pane "$_hp"'
check "what he typed for the chat is kept, the shell does not run it" \
  'test ! -e "$_t/ran" && test "$(tmux show-buffer)" = "touch $_t/ran"'
check "and it pings" 'grep -q "broken-sid did not move" "$_t/pinged"'
rm "$_t/broken"

echo "== move pings when it can't"
: > "$_t/pinged"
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
