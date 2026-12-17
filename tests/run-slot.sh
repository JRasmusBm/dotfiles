#!/bin/sh
#
# tests/run-slot.sh [BIN] — scenarios for bin/run-slot and bin/wt-tell
# against a throwaway tmux server and a fake `claude` (RAS-20: a chat
# revived for a tell gets it and is not closed first; RAS-28: only its
# deadline tell ends a wt w8). Nothing real is
# touched: TMUX_TMPDIR, LOCAL_CONFIG and CLAUDE_CONFIG_DIR are a temp
# dir, the fakes come first on PATH. Needs cc. BIN defaults to this
# checkout's bin/ (point it at another checkout's to compare).

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/rst.XXXX)"
unset TMUX TMUX_PANE RUN_SLOT_ID RUN_SLOT_PENDING
export TMUX_TMPDIR="$_t/s" LOCAL_CONFIG="$_t/cfg" \
  CLAUDE_CONFIG_DIR="$_t/cc" FAKE="$_t/fake" RUN_SLOT_FREE_GB=100 \
  RUN_SLOT_PRESSURE=1 RUN_SLOTS=12
test -n "${KEEP:-}" || trap 'tmux kill-server 2>/dev/null; rm -rf "$_t"' EXIT
mkdir -p "$TMUX_TMPDIR" "$FAKE/bin"
export PATH="$FAKE/bin:$_root/shims:$_bin:$PATH"
# Panes run /bin/sh, whose PATH no shell rc reorders: run-slot types a
# bare `claude`, which must be the fake.
export SHELL=/bin/sh ENV=
_rs="$LOCAL_CONFIG/run-slots"

# claude: forks the zsh below, so tmux shows `claude` as the pane's
# command. It writes its session file (startedAt now, or $FAKE_STARTED
# ms), logs argv and each line typed or each claude-msg message (its
# messaging socket, served by $FAKE/msg.py) to $PWD/.got, shows an
# empty prompt only once $PWD/.ready exists (Claude still starting)
# and exits on /exit.
cat > "$FAKE/claude.c" <<'X'
#include <stdlib.h>
#include <unistd.h>
#include <sys/wait.h>
int main(int c, char **v) {
  char *a[c + 3];
  a[0] = "/bin/zsh"; a[1] = "-f"; a[2] = getenv("FAKE_ZSH");
  for (int i = 1; i < c; i++) a[i + 2] = v[i];
  a[c + 2] = 0;
  pid_t p = fork();
  if (!p) { execv(a[0], a); _exit(127); }
  int s; waitpid(p, &s, 0); return 0;
}
X
cc -o "$FAKE/bin/claude" "$FAKE/claude.c" || exit 1
export FAKE_ZSH="$FAKE/claude.zsh"
cat > "$FAKE_ZSH" <<'X'
sid="${FAKE_SID:-}"
test "${1:-}" = --resume && sid="$2"
w="$(tmux display-message -p -t "$TMUX_PANE" '#S:#{window_id}')"
m="$CLAUDE_CONFIG_DIR/sessions/$$.sock"
python3 "$FAKE/msg.py" "$m" $$ &
{
  printf '{"sessionId":"%s","cwd":"%s","tmux":"%s.%s",' "$sid" "$PWD" "$w" \
    "$TMUX_PANE"
  printf '"messagingSocketPath":"%s",' "$m"
  printf '"startedAt":%s,"status":"idle"}\n' \
    "${FAKE_STARTED:-$(($(date +%s) * 1000))}"
} > "$CLAUDE_CONFIG_DIR/sessions/$$.json"
echo "argv $*" >> .got
until test -f .ready; do sleep 0.2; done
idle() { printf '\n❯ \n-- INSERT --\n'; }
idle
while read -r l; do
  test "$l" = /exit && exit
  echo "said $l" >> .got; idle
done
X
# msg.py SOCK PID: PID's messaging socket, up once .ready exists, for
# as long as PID lives; logs each claude-msg message's body as a typed
# line and reads it at once: its transcript gets the message's id
# (origin.msg_id), as Claude Code writes it, then its answer begins
# (not with $PWD/.mute).
cat > "$FAKE/msg.py" <<'X'
import glob, json, os, socket, sys, time
sp, pid = sys.argv[1], int(sys.argv[2])
while not os.path.exists('.ready'):
    time.sleep(0.2)
    os.kill(pid, 0)
s = socket.socket(socket.AF_UNIX)
s.bind(sp); s.listen(4); s.settimeout(0.5)
while True:
    try:
        os.kill(pid, 0)
    except OSError:
        break
    try:
        c, _ = s.accept()
    except socket.timeout:
        continue
    c.settimeout(5)
    b = b''
    while True:
        d = c.recv(4096)
        if not d:
            break
        b += d
    for l in b.decode().splitlines():
        m = json.loads(l)
        if m.get('type') == 'user':
            body = m['message']['content'].split('\n')[1:-1]
            open('.got', 'a').write('said %s\n' % ' '.join(body))
            sid = m['session_id']
            cd = os.environ['CLAUDE_CONFIG_DIR'] + '/projects'
            tr = (glob.glob('%s/*/%s.jsonl' % (cd, sid))
                  or ['%s/p/%s.jsonl' % (cd, sid)])[0]
            at = time.strftime('%Y-%m-%dT%H:%M:%S.000Z', time.gmtime())
            open(tr, 'a').write(json.dumps({
                'type': 'user', 'message': m['message'], 'isMeta': True,
                'timestamp': at, 'sessionId': sid,
                'origin': {'kind': 'peer', 'msg_id': m['msg_id'],
                           'body': '\n'.join(body)}},
                separators=(',', ':')) + '\n')
            if not os.path.exists('.mute'):
                open(tr, 'a').write('{"type":"assistant","timestamp":'
                                    '"%s","message":{}}\n' % at)
            sys.stdout.write('\n\u276f \n-- INSERT --\n')
            sys.stdout.flush()
    c.close()
os.unlink(sp)
X
for _c in notify notif; do
  printf '#!/bin/sh\necho "$*" >> "$FAKE/%s"\n' "$_c" > "$FAKE/bin/$_c"
done
chmod +x "$FAKE/bin/"*

_pass=0 _fail=0
_ok() { _pass=$((_pass + 1)); echo "ok   $1"; }
_no() { _fail=$((_fail + 1)); echo "FAIL $1"; }
_check() { if eval "$2"; then _ok "$1"; else _no "$1"; fi; }
_wait() {
  _n=0
  until eval "$1" || test "$_n" -ge 40; do
    _n=$((_n + 1)); perl -e 'select undef, undef, undef, 0.25'
  done
}

_given() {
  tmux kill-server 2>/dev/null
  rm -rf "$LOCAL_CONFIG" "$CLAUDE_CONFIG_DIR" "$_t/w/.worktrees/.worktrees" \
    "$FAKE/notify" "$FAKE/notif"
  mkdir -p "$_rs" "$LOCAL_CONFIG/worktrees" "$CLAUDE_CONFIG_DIR/sessions" \
    "$CLAUDE_CONFIG_DIR/projects/p" "$_t/w/.worktrees/.worktrees"
  tmux -f /dev/null new-session -d -s _ /bin/sh
}

# _transcript SID [TEXT]: its last turn ended 64 hours ago, on TEXT
# (no question).
_transcript() {
  _at="$(date -u -r $(($(date +%s) - 230400)) +%Y-%m-%dT%H:%M:%S)"
  printf '%s\n' \
    "{\"type\":\"user\",\"timestamp\":\"$_at.000Z\",\"message\":{}}" \
    "{\"type\":\"assistant\",\"timestamp\":\"$_at.000Z\",$(
      )\"message\":{\"content\":[{\"type\":\"text\",$(
      )\"text\":\"${2:-Done.}\"}]}}" \
    > "$CLAUDE_CONFIG_DIR/projects/p/$1.jsonl"
}

# _closed NAME: run-slot closed NAME's Claude 64 hours ago; its cli
# pane is a shell now.
_closed() {
  mkdir -p "$_t/w/.worktrees/$1"
  tmux new-session -d -s "$1" -n cli -c "$_t/w/.worktrees/$1" /bin/sh
  _p="$(tmux display-message -p -t "=$1:cli" '#{pane_id}')"
  _transcript "s$1"
  ln -s p "$CLAUDE_CONFIG_DIR/projects/$(cd "$_t/w/.worktrees/$1" \
    && pwd -P | sed 's/[^A-Za-z0-9]/-/g')" 2>/dev/null
  printf '%s\ts%s\t%s\t%s\t%s\t1000\t%s\tclosed\n' "$(date +%s)" "$1" \
    "$_p" "$1" "$_t/w/.worktrees/$1" "$(($(date +%s) - 230400))" >> "$_rs/closed"
  echo "$_p"
}

# _open NAME: a Claude that started (and last spoke) 64 hours ago.
_open() {
  mkdir -p "$_t/w/.worktrees/$1"; : > "$_t/w/.worktrees/$1/.ready"
  _transcript "s$1"
  tmux new-session -d -s "$1" -n cli -c "$_t/w/.worktrees/$1" \
    "FAKE_SID=s$1 FAKE_STARTED=$((($(date +%s) - 230400) * 1000)) \
exec $FAKE/bin/claude"
}

_up() { test -n "$(grep -l "\"s$1\"" "$CLAUDE_CONFIG_DIR"/sessions/*.json \
  2>/dev/null)"; }
_cmd() { tmux display-message -p -t "=$1:cli" '#{pane_current_command}'; }
_said() { grep -c "^said $2\$" "$_t/w/.worktrees/$1/.got" 2>/dev/null; }
_tell() {
  wt-tell "$_t/w/.worktrees/pla" deployed:production:9073 "#9073 on production" \
    "PR 9073 is on production"
}

# --- replay of 10:41/10:45: a tell revives the chat, Claude is still
# starting when wt-tell would type, then close runs
_given
_closed pla >/dev/null
_tell; _rc=$?
_wait '_up pla'
_check "tell: wt-tell revives the closed chat by its session id" \
  'grep -qx "argv --resume spla" "$_t/w/.worktrees/pla/.got"'
_check "tell: handed to run-slot (exit 0), not yet told" \
  'test "$_rc" = 0 && ! grep -q deployed "$LOCAL_CONFIG/wt-told" 2>/dev/null'
_check "tell: run-slot ls shows it pending" \
  'run-slot ls | grep -q "^pending	tell:pla:deployed:production:9073	"'
run-slot pump >/dev/null
_check "tell: Claude still starting, the pump keeps it pending" \
  'test "$(_said pla "PR 9073 is on production")" = 0 \
    && run-slot ls | grep -q "^pending	tell:pla:"'
run-slot close >/dev/null
_check "close: a chat revived minutes ago is not closed, 64h idle or not" \
  'test "$(_cmd pla)" = claude \
    && run-slot close -n -v | grep -q "^keep	pla	started 0m ago"'
# Two minutes on: the revive's reservation is over, Claude is ready.
: > "$_rs/reserved"; : > "$_t/w/.worktrees/pla/.ready"
_wait 'claude-pane-idle "$(tmux display-message -p -t =pla:cli "#{pane_id}")"'
_check "close: a pending tell keeps it open past the start grace" \
  'RUN_SLOT_CLOSE_MIN=0 run-slot close -n -v \
    | grep -q "^keep	pla	tell on its way (tell:pla:deployed"'
run-slot pump >/dev/null
_wait 'test "$(_said pla "PR 9073 is on production")" = 1'
wt-tell --settle  # wt-sync, each minute: the chat read it
_check "tell: delivered once Claude is ready, recorded as told" \
  'test "$(_said pla "PR 9073 is on production")" = 1 \
    && grep -qx "$_t/w/.worktrees/pla	deployed:production:9073" \
      "$LOCAL_CONFIG/wt-told"'
run-slot pump >/dev/null
_check "tell: no longer pending" '! run-slot ls | grep -q "^pending"'
run-slot pump >/dev/null; _tell
_check "tell: told once, however often it runs again" \
  'test "$(_said pla "PR 9073 is on production")" = 1'
# The tell's reservation over too: only the start grace is left.
: > "$_rs/reserved"
RUN_SLOT_CLOSE_MIN=0 run-slot close >/dev/null
_wait 'test "$(_cmd pla)" != claude'
_check "close: once told and idle, the rule closes it again" \
  'test "$(_cmd pla)" != claude && grep -q "	close	spla	" "$_rs/run-slot.log"'

# --- closes (RAS-306): a tell, sent once by a sender that never asks
# again, survives its chat being closed at any moment. _kill NAME: I
# close its Claude. _min: wt-sync's minute. _aged: 31 s went by since
# the starts run-slot knows of.
_kill() {
  tmux respawn-pane -k -t "=$1:cli" /bin/sh
  _wait '! _up_live '"$1"
}
_up_live() {
  for _f in $(grep -l "\"s$1\"" "$CLAUDE_CONFIG_DIR"/sessions/*.json \
    2>/dev/null); do
    ! kill -0 "$(basename "$_f" .json)" 2>/dev/null || return 0
  done
  return 1
}
_min() { wt-tell --settle; run-slot close; run-slot pump; } >/dev/null 2>&1
_aged() {
  awk -F '\t' -v OFS='\t' 'NF > 4 { $5 -= 31 } 1' "$_rs/reserved" \
    > "$_rs/r2" && mv "$_rs/r2" "$_rs/reserved"
}
_starts() { grep -c '^argv' "$_t/w/.worktrees/$1/.got" 2>/dev/null; }
_one() { wt-tell "$_t/w/.worktrees/$1" k "ping" "one off" >/dev/null; }
_toldk() { grep -qx "$_t/w/.worktrees/$1	k" "$LOCAL_CONFIG/wt-told" \
  2>/dev/null; }
# _live_tell NAME: NAME's running chat was handed the tell.
_live_tell() {
  _given; mkdir -p "$_t/w/.worktrees/$1"; rm -f "$_t/w/.worktrees/$1/.got"
  _closed "$1" >/dev/null; : > "$_t/w/.worktrees/$1/.ready"
  run-slot revive "s$1" >/dev/null
  _wait "_up_live $1 && grep -q argv '$_t/w/.worktrees/$1/.got'"
  _wait "test -S \"\$(echo $CLAUDE_CONFIG_DIR/sessions/*.sock)\""
}

_live_tell cla; : > "$_t/w/.worktrees/cla/.mute"; _one cla
_wait 'test "$(_said cla "one off")" = 1'
_min
_check "closed: read, not answered yet, is not told" '! _toldk cla'
_kill cla; _aged; _min
_check "closed before it answered: its chat is brought back" \
  '_wait "_up_live cla"; _up_live cla'
rm "$_t/w/.worktrees/cla/.mute"; : > "$_rs/reserved"
_wait 'run-slot pump >/dev/null; test "$(_said cla "one off")" = 2'
_check "closed before it answered: the tell is delivered again" \
  'test "$(_said cla "one off")" = 2'
_min; _min
_check "answered: told, nothing pending, not told thrice" \
  '_toldk cla && test ! -s "$_rs/pending" \
    && test "$(_said cla "one off")" = 2'
_kill cla; _min; _min
_check "closed after it answered: stays closed" '! _up_live cla'

_given; rm -f "$_t/w/.worktrees/clb/.ready"
_closed clb >/dev/null; _one clb; _wait '_up_live clb'
_aged; run-slot pump >/dev/null
_check "a slow start keeps its slot, and no second Claude starts" \
  'grep -q "	revive:clb	1	" "$_rs/reserved" && test "$(_starts clb)" = 1'
_kill clb; _aged; run-slot pump >/dev/null; _wait '_up_live clb'
_check "closed while starting: the next pump starts it again" \
  '_up_live clb && test "$(_starts clb)" = 2'

# The chat by its id: resumed by hand, still starting (no session file).
_given; rm -f "$_t/w/.worktrees/clc/.got"; _closed clc >/dev/null
printf '{"type":"user","cwd":"%s"}\n' "$(cd "$_t/w/.worktrees/clc" && pwd -P)" \
  >> "$CLAUDE_CONFIG_DIR/projects/p/sclc.jsonl"
printf '#!/bin/sh\nexec sleep 600\n' > "$_t/slow.zsh"
tmux new-window -d -t =clc: -n hand \
  "FAKE_ZSH=$_t/slow.zsh exec $FAKE/bin/claude --resume sclc"
_wait 'claude-pane starting sclc'
WT_TELL_SID=sclc wt-tell "$_t/w/.worktrees/clc" k ping "one off"
_check "resumed by hand, still starting: pends, no second Claude" \
  'grep -q "	tell:clc:k	" "$_rs/pending" && test ! -e "$_t/w/.worktrees/clc/.got"'
tmux kill-window -t =clc:hand
_wait '! claude-pane starting sclc'
run-slot pump >/dev/null; _wait '_up_live clc'
_check "that one closed: the pump starts it" 'test "$(_starts clc)" = 1'

# No chat ran there: the tell is a fresh chat's prompt.
_given; mkdir -p "$_t/w/.worktrees/cld"; rm -f "$_t/w/.worktrees/cld/.got"
tmux new-session -d -s cld -n cli -c "$_t/w/.worktrees/cld" /bin/sh
_one cld; _wait 'test "$(_starts cld)" = 1'
_min
_check "a fresh chat still starting: not told, not started twice" \
  '! _toldk cld && test "$(_starts cld)" = 1'
_sid="$(cut -f3 "$LOCAL_CONFIG/wt-tell-sent")"
echo '{"type":"user"}' >> "$CLAUDE_CONFIG_DIR/projects/p/$_sid.jsonl"
tmux respawn-pane -k -t =cld:cli /bin/sh
awk -F '\t' -v OFS='\t' '{ $5 -= 31 } 1' "$LOCAL_CONFIG/wt-tell-sent" \
  > "$_t/s2" && mv "$_t/s2" "$LOCAL_CONFIG/wt-tell-sent"
_wait '! pgrep -f "$FAKE_ZSH --session-id" >/dev/null'
_aged; _min; _wait 'test "$(_starts cld)" = 2'
_check "a fresh chat closed before it answered: started again" \
  'test "$(_starts cld)" = 2'

# Its place: asked first, closed, it is not queued behind a later one.
_given
printf '%s\ttell\ttell:b:k\t["true"]\n' "$(($(date +%s) - 60))" > "$_rs/queue"
RUN_SLOTS=0 RUN_SLOT_ASKED=$(($(date +%s) - 120)) \
  run-slot gate tell tell:a:k -- true
_check "place: a tell asked earlier goes first" \
  'test "$(run-slot ls | grep ^queued | head -1 | cut -f3)" = tell:a:k'

# --- focus: I focus a closed pane, it is revived, close runs
_given
_p="$(_closed foc)"; : > "$_t/w/.worktrees/foc/.ready"
run-slot focus "$_p" >/dev/null
_wait '_up foc'
_wait 'claude-pane-idle "$_p"'
run-slot close >/dev/null
_check "focus: a chat revived on focus is not closed a minute later" \
  'test "$(_cmd foc)" = claude \
    && run-slot close -n -v | grep -q "^keep	foc	started 0m ago"'

# --- focus after a tmux restart (RAS-131): the worktree's session is
# rebuilt, its shell pane has a new id, the closed row the old one
_given
_old="$(_closed rst)"; : > "$_t/w/.worktrees/rst/.ready"
tmux kill-server; tmux -f /dev/null new-session -d -s _ /bin/sh
tmux new-session -d -s other /bin/sh
tmux new-session -d -s rst -n cli -c "$_t/w/.worktrees/rst" /bin/sh
_p="$(tmux display-message -p -t =rst:cli '#{pane_id}')"
_check "restart: the rebuilt pane has another id" 'test "$_p" != "$_old"'
run-slot focus "$(tmux list-panes -t =other -F '#{pane_id}')" >/dev/null
_check "restart: a focus in another session revives nothing" '! _up rst'
run-slot focus "$_p" >/dev/null
_wait '_up rst'
_check "restart: a focus on the worktree's shell resumes its chat" \
  'grep -qx "argv --resume srst" "$_t/w/.worktrees/rst/.got"'
# Closed again, then resumed by hand and exited: not brought back.
_given
_p="$(_closed hnd)"; : > "$_t/w/.worktrees/hnd/.ready"
_transcript shnd; sed -i.bak "s/\"timestamp\":\"[^\"]*\"/\"timestamp\":\"$(
  date -u -r $(($(date +%s) + 120)) +%Y-%m-%dT%H:%M:%S).000Z\"/" \
  "$CLAUDE_CONFIG_DIR/projects/p/shnd.jsonl"
run-slot focus "$_p" >/dev/null
_check "restart: a chat used since it closed is not brought back" \
  '! grep -q argv "$_t/w/.worktrees/hnd/.got" 2>/dev/null'
# An old closed row (8 days) stays while its worktree does.
_given
_closed eig >/dev/null; : > "$_t/w/.worktrees/eig/.ready"
gsed -i "s/^[0-9]*\(\tseig\t\)/$(($(date +%s) - 691200))\1/" "$_rs/closed"
_closed nxt >/dev/null
run-slot park snew "$(tmux display-message -p -t =nxt:cli '#{pane_id}')" \
  nxt "$_t/w/.worktrees/nxt" >/dev/null
_check "expiry: an 8-day-old closed row survives the next close" \
  'grep -q "	seig	" "$_rs/closed"'

# --- asks (RAS-131): a question before a trailer, or a "say go"
_given
_transcript sq1 'Should I delete those 2 rows? I recommend yes.'
_transcript sq2 'Please run /mcp, reconnect, then say \\\"go\\\".'
_transcript sq3 'Shipped. Nothing here needs you.'
# Their turns ended 64 hours ago: within a 4000-minute ASK_MIN the
# ask brings them back, past the default 120 not (RAS-164).
_check "asks: a question then I recommend yes keeps it" \
  'test "$(RUN_SLOT_ASK_MIN=4000 run-slot needs-open sq1 q1)" = "asked me"'
_check "asks: please run /mcp, say go keeps it" \
  'test "$(RUN_SLOT_ASK_MIN=4000 run-slot needs-open sq2 q2)" = "asked me"'
_check "asks: nothing here needs you does not" \
  '! RUN_SLOT_ASK_MIN=4000 run-slot needs-open sq3 q3'
_check "asks: an ask older than ASK_MIN does not" '! run-slot needs-open sq1 q1'

# --- control: started and idle 64 hours ago, nothing on its way
_given
_open old; _wait '_up old'
_wait 'claude-pane-idle "$(tmux display-message -p -t =old:cli "#{pane_id}")"'
_check "control: an old idle chat is still a close candidate" \
  'run-slot close -n | grep -q "^close	old	"'

# --- background work: a subagent still running, per its transcript
_sub="$CLAUDE_CONFIG_DIR/projects/p/sold/subagents"
mkdir -p "$_sub"
cat > "$_sub/agent-done.jsonl" <<'X'
{"type":"assistant","message":{"stop_reason":"tool_use","content":[{"type":"tool_use","id":"h1","name":"SubagentHandback","input":{"message":"r"}}]}}
{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"h1","content":"Report delivered to your caller"}]}}
X
_check "background: a subagent that handed its report back holds nothing" \
  'run-slot close -n | grep -q "^close	old	"'
cat > "$_sub/agent-run.jsonl" <<'X'
{"type":"assistant","message":{"stop_reason":"tool_use","content":[{"type":"tool_use","id":"u1","name":"Edit","input":{"file_path":"/a"}}]}}
X
_check "background: a subagent mid tool call keeps it" \
  'run-slot close -n -v | grep -q "^keep	old	background work (1 subagent)"'
touch -t "$(date -v-2H +%Y%m%d%H%M)" "$_sub/agent-run.jsonl"
cat > "$_sub/agent-cut.jsonl" <<'X'
{"type":"assistant","message":{"stop_reason":"tool_use","content":[{"type":"tool_use","id":"b1","name":"Bash","input":{"command":"git fetch"}}]}}
X
touch -t "$(date -v-5M +%Y%m%d%H%M)" "$_sub/agent-cut.jsonl"
_check "background: one cut off mid Bash (no shell left) holds nothing" \
  'run-slot close -n | grep -q "^close	old	"'
_check "background: one silent for 2 hours no longer does" \
  'run-slot close -n | grep -q "^close	old	"'
rm -r "$CLAUDE_CONFIG_DIR/projects/p/sold"
_transcript sold 'Should I delete those 2 rows? I recommend yes.'
_check "asks: an ask 64 hours old no longer keeps it open (RAS-164)" \
  'run-slot close -n | grep -q "^close	old	"'
_check "asks: within ASK_MIN it does" \
  'RUN_SLOT_ASK_MIN=4000 run-slot close -n -v | grep -q "^keep	old	asked me"'

# --- w8: an open wt w8 keeps nothing open, its tell revives the chat
printf 'old\tfeat/x\t2026-11-06T17:43\tCI on rebased #8918\t1793979805\n' \
  > "$LOCAL_CONFIG/worktrees/repo.waiting"
_check "w8: a chat whose worktree has a wt w8 still closes (RAS-201)" \
  'run-slot close -n | grep -q "^close	old	"'

# --- park (wd park): a named chat closes past its ask
_check "park: a named session is closed" \
  'run-slot close -n old | grep -q "^close	old	"'
_check "park: a name with no Claude says so" \
  'run-slot close -n gone | grep -qx "keep	gone	no Claude running"'
_check "park: unnamed sessions are left alone" \
  'test -z "$(run-slot close -n gone | grep old)"'
tmux copy-mode -t =old:cli
_check "park: never a chat whose prompt isn't free (copy mode)" \
  'run-slot close old | grep -qx "keep	old	prompt not empty"'
tmux send-keys -t =old:cli -X cancel
_wait 'claude-pane-idle "$(tmux display-message -p -t =old:cli "#{pane_id}")"'
# A turn starts between the check and the /exit: the first
# claude-pane-idle (the check) marks the session busy, as Claude would.
mkdir -p "$FAKE/flip"
cat > "$FAKE/flip/claude-pane-idle" <<X
#!/bin/sh
test -f "$FAKE/flipped" || {
  : > "$FAKE/flipped"
  f="\$(grep -l '"sold"' "$CLAUDE_CONFIG_DIR"/sessions/*.json)"
  gsed -i 's/"status":"idle"/"status":"busy"/' "\$f"
}
exec "$_bin/claude-pane-idle" "\$@"
X
chmod +x "$FAKE/flip/claude-pane-idle"
_check "park: a chat busy by the time of its /exit is kept" \
  'PATH="$FAKE/flip:$PATH" run-slot close old | grep -qx "keep	old	busy" \
    && test "$(_cmd old)" = claude'
gsed -i 's/"status":"busy"/"status":"idle"/' \
  "$(grep -l '"sold"' "$CLAUDE_CONFIG_DIR"/sessions/*.json)"
_check "park: closed, without waiting for it to exit" \
  'run-slot close old | grep -q "^close	old	"'
_wait 'test "$(_cmd old)" != claude'
_check "park: closed and recorded with its session id" \
  'test "$(_cmd old)" != claude && run-slot ls | grep -q "^closed	old	%[0-9]*	sold	"'
sleep 30 & _pid=$!
run-slot reap "sold:$_pid:old:%1"
_check "park: a Claude still up 5 s after /exit loses its closed row" \
  '! grep -q "	sold	" "$_rs/closed" \
    && grep -q "	close-failed	sold	.*old %1 still up" "$_rs/run-slot.log"'
kill "$_pid"

# --- w8 tells (RAS-28): another tell leaves the agent's wt w8 open and
# reminds it; the deadline tell ends it and drops the overdue row
_given
_open wai; _wait '_up wai'
_wait 'claude-pane-idle "$(tmux display-message -p -t =wai:cli "#{pane_id}")"'
printf 'wai\tfeat/wai\t2999-01-01T14:32\tcheck pool after merge\t17\t%s\n' \
  "$_t/w" > "$LOCAL_CONFIG/worktrees/w.waiting"
wt-tell "$_t/w/.worktrees/wai" merged:620 "#620 merged" "PR 620 is merged." \
  >/dev/null
_wait 'test "$(_said wai "PR 620 is merged.*")" = 1'
_check "w8: a merge tell leaves the w8 row in place" \
  'grep -q "^wai	" "$LOCAL_CONFIG/worktrees/w.waiting"'
_check "w8: the merge tell says what the w8 waits on, until when, wt ip" \
  'grep -qxF "said PR 620 is merged. Your wt w8 is still open: check pool \
after merge, until 2999-01-01 14:32. If this tell was that event, run wt w8 \
done; else it stays open." "$_t/w/.worktrees/wai/.got"'
_check "w8: the merge tell leaves the overdue inbox row" \
  '! grep -q seen-ref "$FAKE/notif" 2>/dev/null'
# Its deadline passed, its own tell still queued (Claude was busy).
sed -i '' 's/2999-01-01T14:32/2020-11-09T14:32/' \
  "$LOCAL_CONFIG/worktrees/w.waiting"
wt-tell "$_t/w/.worktrees/wai" ci:abc "CI red" "CI failed on abc." >/dev/null
_wait 'test "$(_said wai "CI failed on abc.*")" = 1'
_check "w8: past its deadline a tell says the w8 is overdue, check now" \
  'grep -qxF "said CI failed on abc. Your wt w8 is overdue (since \
2020-11-09 14:32): check pool after merge. Check on it now. If this tell was \
that event, run wt w8 done; else it stays open." "$_t/w/.worktrees/wai/.got"'
wt-tell "$_t/w/.worktrees/wai" w8:wai:17 "Overdue: wai" \
  "Your wt w8 deadline passed." >/dev/null
_wait 'test "$(_said wai "Your wt w8 deadline passed.")" = 1'
wt-tell --settle
_check "w8: the deadline tell is told as is, no reminder" \
  'test "$(grep -c "deadline passed.*w8 done" "$_t/w/.worktrees/wai/.got")" = 0'
_check "w8: the deadline tell ends the w8" \
  '! grep -q "^wai	" "$LOCAL_CONFIG/worktrees/w.waiting"'
_check "w8: the deadline tell drops the overdue inbox row" \
  'grep -qx "seen-ref w/wai" "$FAKE/notif"'
wt-tell "$_t/w/.worktrees/wai" deployed:620 "#620 live" "PR 620 is live." \
  >/dev/null
_wait 'test "$(_said wai "PR 620 is live.")" = 1'
_check "w8: with no w8 open a tell is told as is" \
  'test "$(grep -c "^said PR 620 is live" "$_t/w/.worktrees/wai/.got")" = 1'
_check "w8: a pinged tell (worktree gone) leaves the w8 too" '
  printf "gon\tfeat/gon\t2026-11-09T14:32\tx\t18\n" \
    >> "$LOCAL_CONFIG/worktrees/w.waiting"
  WT_TELL_NO_REVIVE=1 wt-tell "$_t/w/.worktrees/gon" merged:7 "#7 merged" \
    "PR 7 is merged." >/dev/null
  grep -q "#7 merged" "$FAKE/notify" \
    && grep -q "^gon	" "$LOCAL_CONFIG/worktrees/w.waiting"'

# --- expiry: a pending tell is dropped after 3 days
_given
printf '%s\ttell:gone:k\t["false"]\n' "$(($(date +%s) - 260000))" \
  > "$_rs/pending"
run-slot pump >/dev/null
_check "expiry: a 3-day-old pending tell is dropped and logged" \
  'test ! -s "$_rs/pending" && grep -q "	drop	tell:gone:k	" \
    "$_rs/run-slot.log"'

# --- gate: a revive goes past the cap, a hold keeps its place
_given
_g() { RUN_SLOTS=1 run-slot gate "$1" "$2" -- >/dev/null 2>&1; echo $?; }
_check "gate: the first start takes the one slot" 'test "$(_g start a)" = 0'
_check "gate: the next start waits on the cap" 'test "$(_g start c)" = 75'
_g start d >/dev/null
_check "gate: a revive goes past the cap" 'test "$(_g revive r)" = 0'
: > "$_rs/reserved"
RUN_SLOTS=1 run-slot pump >/dev/null
_check "hold: the pump holds c's slot, c keeps its place in the queue" \
  'grep -q "	c	0$" "$_rs/reserved" \
    && cut -f3 "$_rs/queue" | tr "\n" " " | grep -qx "c d "'
_check "hold: d stays behind c's hold" 'test "$(_g start d)" = 75'
printf '%s\tc\t0\n' "$(($(date +%s) - 1))" > "$_rs/reserved"
RUN_SLOTS=1 run-slot pump >/dev/null
_check "hold: a lapsed hold is dropped, d gets the slot" \
  'grep -q "	drop	c	.*hold lapsed" "$_rs/run-slot.log" \
    && grep -q "	d	0$" "$_rs/reserved" \
    && test "$(cut -f3 "$_rs/queue")" = d'
_check "hold: c asking again queues behind d" \
  'test "$(_g start c)" = 75 \
    && cut -f3 "$_rs/queue" | tr "\n" " " | grep -qx "d c "'
_check "hold: d uses its slot and leaves the queue" \
  'test "$(_g start d)" = 0 && test "$(cut -f3 "$_rs/queue")" = c'

# --- starting: a start's slot frees once its Claude shows a status
# _sess NAME SID STATUS AGE: a live Claude in tmux session NAME whose
# status changed AGE seconds ago. _res ID USED: reserved just now.
_sess() {
  sleep 600 & _sp="$_sp $!"
  printf '{"sessionId":"%s","tmux":"%s:@1.%%1","status":"%s",%s}\n' \
    "$2" "$1" "$3" "\"statusUpdatedAt\":$((($(date +%s) - $4) * 1000))" \
    > "$CLAUDE_CONFIG_DIR/sessions/$!.json"
}
_res() {
  printf '%s\t%s\t%s\n' "$(($(date +%s) + 110))" "$1" "$2" \
    >> "$_rs/reserved"
}
_room() { run-slot ls | head -1; }
_sid=0a1b2c3d-0000-4000-8000-00000000abcd
_given; _sp=
_res "revive:a:$_sid" 1
_sess a "$_sid" idle 60
_check "starting: a revived chat's old idle keeps its slot" \
  '_room | grep -q "0 busy + 0 parked + 1 starting"'
_given; _sp=
_res "revive:a:$_sid" 1
_sess a "$_sid" idle 0
_check "starting: idle since the admit frees the slot" \
  '_room | grep -q "0 busy + 0 parked + 0 starting"'
_given; _sp=
_res "revive:$_sid" 1
_sess other "$_sid" busy 0
_check "starting: busy counts once, as busy (revive by session id)" \
  '_room | grep -q "1 busy + 0 parked + 0 starting"'
_given; _sp=
_res "tell:b:k:1" 1
_res "revive:c" 1
_res "new:d" 1
_sess b - busy 0
_sess c - waiting 0
_sess d - shell 0
_check "starting: tell, revive and new by tmux session" \
  '_room | grep -q "1 busy + 0 parked + 0 starting"'
_given; _sp=
_res "revive:e" 0
_res "revive:f" 1
_sess e - idle 0
_check "starting: an unclaimed hold and a Claude not yet up keep theirs" \
  '_room | grep -q "0 busy + 0 parked + 2 starting"'
_given; _sp=
_res "revive:g" 1
_check "starting: the start's memory counts until it shows" \
  'RUN_SLOT_FREE_GB=10 RUN_SLOT_MIN_GB=9.8 RUN_SLOT_FLOOR=0 _room \
    | grep -q "^room: 9.5 GB free (min 9.8)"'
_sess g - idle 0
_check "starting: and frees with it" \
  'RUN_SLOT_FREE_GB=10 RUN_SLOT_MIN_GB=9.8 RUN_SLOT_FLOOR=0 _room \
    | grep -q "^room: room;"'
kill $_sp 2>/dev/null

# --- wait: prints its place, goes once there is room
_given
printf '%s\tx\t1\n' "$(($(date +%s) + 600))" > "$_rs/reserved"
RUN_SLOTS=1 run-slot wait start w > "$_t/wait.out" 2>&1 &
_wp=$!
_wait 'grep -q queued "$_t/wait.out"'
_check "wait: shows its place and why" \
  'grep -qx "run-slot: queued, place 1 of 1 (1 working (cap 1); run-slot ls)" \
    "$_t/wait.out"'
: > "$_rs/reserved"
_wait '! kill -0 $_wp 2>/dev/null'
wait "$_wp"; _rc=$?
_check "wait: admitted once room frees, exit 0" \
  'test "$_rc" = 0 && grep -qx "run-slot: your turn" "$_t/wait.out"'
printf '%s\tx\t1\n' "$(($(date +%s) + 600))" > "$_rs/reserved"
RUN_SLOTS=1 run-slot wait start h > "$_t/wait.out" 2>&1 &
_wp=$!
_wait 'grep -q queued "$_t/wait.out"'
kill -HUP "$_wp"
wait "$_wp"
_check "wait: its pane closed, it leaves the queue" \
  '! grep -q "	h	" "$_rs/queue" && grep -q "	left	h	" "$_rs/run-slot.log"'

# --- needs-open: which chats a dead server's revive brings back now
_given
_transcript sold
_check "needs-open: an old idle chat with nothing on its way stays closed" \
  '! run-slot needs-open sold old >/dev/null'
_now="$(date -u +%Y-%m-%dT%H:%M:%S)"
printf '%s\n' "{\"type\":\"assistant\",\"timestamp\":\"$_now.000Z\",$(
  )\"message\":{\"content\":[{\"type\":\"text\",\"text\":\"Done.\"}]}}" \
  > "$CLAUDE_CONFIG_DIR/projects/p/snew.jsonl"
_check "needs-open: a turn that just ended comes back" \
  'run-slot needs-open snew new | grep -q "^turn ended 0m ago"'
printf 'old\tfeat/x\t2026-11-06T17:43\tCI\t1793979805\n' \
  > "$LOCAL_CONFIG/worktrees/repo.waiting"
_check "needs-open: an open wt w8 stays closed, its tell revives it" \
  '! run-slot needs-open sold old >/dev/null'

# --- parked: an agent whose Bash only waits in the pool (RAS-31)
# parker(): Claude 1 runs a shell (2); its children are the cases.
_parked() {
  python3 - "$_bin/run-slot" "$@" <<'X'
import importlib.machinery, importlib.util, json, sys
l = importlib.machinery.SourceFileLoader('rs', sys.argv[1])
rs = importlib.util.module_from_spec(importlib.util.spec_from_loader('rs', l))
l.exec_module(rs)
ps = {1: (0, 'claude'), 2: (1, '/bin/zsh -c source shell-snapshots/s.sh')}
for i, c in enumerate(sys.argv[2:]):
    ps[10 + i] = (2, c)
with open(rs.POOL_STATE, 'w') as f:
    json.dump({'queue': [{'waiter': p} for p in ps if 'pool' in ps[p][1]]}, f)
sys.exit(0 if rs.parker(ps)(1) else 1)
X
}
mkdir -p "$LOCAL_CONFIG/pool"
_check "parked: queued in the pool behind | tail -30" \
  '_parked "pool take heavy 2" "tail -30"'
_check "parked: a CI watch behind | tee and grep" \
  '_parked "gh pr checks 1 --watch" "tee x.log" "/usr/bin/grep -v ok"'
_check "working: a shell running only tail -f" '! _parked "tail -f log"'
_check "working: a build behind | tail" '! _parked "yarn build" "tail -5"'

# --- background shells: a Bash tool shell still under an idle Claude
_shells() {
  python3 - "$_bin/claude-live" <<'X'
import importlib.machinery, importlib.util, sys
l = importlib.machinery.SourceFileLoader('cl', sys.argv[1])
cl = importlib.util.module_from_spec(importlib.util.spec_from_loader('cl', l))
l.exec_module(cl)
ps = {1: (0, 'claude'), 2: (1, 'node mcp.js'),
      3: (1, '/bin/zsh -c source shell-snapshots/s.sh && eval x'),
      4: (3, 'sleep 600')}
print(cl.background('', 1, ps), cl.background('', 2, ps))
X
}
_check "background: a tool shell under Claude counts, an MCP server not" \
  'test "$(_shells)" = "1 shell None"'

echo "$_pass passed, $_fail failed"
test "$_fail" = 0
