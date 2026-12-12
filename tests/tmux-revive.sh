#!/bin/sh
#
# tests/tmux-revive.sh [SCRIPT] — scenarios for bin/tmux-revive
# against a throwaway tmux server and a fake `claude`. Nothing real
# is touched: TMUX_TMPDIR, LOCAL_CONFIG and CLAUDE_CONFIG_DIR are a
# temp dir, the fakes come first on PATH. Needs cc (the fake claude
# is a binary so tmux shows `claude` as the pane's command), jq and
# macOS date. SCRIPT defaults to this checkout's bin/tmux-revive.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_rev="${1:-$_root/bin/tmux-revive}"
# Short: a tmux socket path must fit in 104 bytes.
_t="$(mktemp -d /tmp/trv.XXXX)"
unset TMUX TMUX_PANE
export TMUX_TMPDIR="$_t/s" LOCAL_CONFIG="$_t/cfg" \
  CLAUDE_CONFIG_DIR="$_t/cc" FAKE="$_t/fake" SHELL=/bin/sh ENV=
test -n "${KEEP:-}" || trap 'tmux kill-server 2>/dev/null; rm -rf "$_t"' EXIT
mkdir -p "$TMUX_TMPDIR" "$FAKE/bin"
export PATH="$FAKE/bin:$_root/shims:$_root/bin:$PATH"

# claude: forks the zsh below. It writes the session file
# claude-pane reads, logs argv and each line typed to $PWD/.got, and
# shows the spinner when $PWD/.work exists on a fresh start; else an
# empty prompt in INSERT mode.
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
export FAKE_ZSH="$FAKE/claude.zsh" TMUX_REVIVE_CLAUDE="$FAKE/bin/claude"
cat > "$FAKE_ZSH" <<'X'
sid="${FAKE_SID:-}"
test "${1:-}" = --resume && sid="$2"
w="$(tmux display-message -p -t "$TMUX_PANE" '#S:#{window_id}')"
printf '{"sessionId":"%s","cwd":"%s","tmux":"%s.%s"}\n' \
  "$sid" "$PWD" "$w" "$TMUX_PANE" > "$CLAUDE_CONFIG_DIR/sessions/$$.json"
echo "argv $*" >> .got
idle() { printf '\n❯ \n-- INSERT --\n'; }
if test -z "${1:-}" && test -f .work; then
  echo '✻ Cogitating… (3s · esc to interrupt)'
else idle
fi
while read -r l; do echo "said $l" >> .got; idle; done
X
for _c in notify; do
  printf '#!/bin/sh\necho "$*" >> "$FAKE/%s"\n' "$_c" > "$FAKE/bin/$_c"
done
# run-slot: logs each call, admits every wait.
printf '#!/bin/sh\necho "$*" >> "$FAKE/run-slot.log"\n' \
  > "$FAKE/bin/run-slot"
printf '#!/bin/sh\necho "--resume $2"\n' > "$FAKE/bin/claude-fresh"
printf '#!/bin/sh\nexit 1\n' > "$FAKE/bin/source_tmux_script"
cat > "$FAKE/bin/default_tmux_session" <<'X'
#!/bin/sh
tmux new-session -d -s "$TMUX_SESSION_NAME" -n cli -c "$PWD" /bin/sh
X
chmod +x "$FAKE/bin/"*

_pass=0 _fail=0
_ok() { _pass=$((_pass + 1)); echo "ok   $1"; }
_no() { _fail=$((_fail + 1)); echo "FAIL $1"; }
_check() { if eval "$2"; then _ok "$1"; else _no "$1"; fi; }

_given() {
  tmux kill-server 2>/dev/null
  rm -rf "$LOCAL_CONFIG" "$CLAUDE_CONFIG_DIR" "$_t/w" "$FAKE/notify" \
    "$FAKE/run-slot.log"
  mkdir -p "$LOCAL_CONFIG" "$CLAUDE_CONFIG_DIR/sessions" "$_t/w"
}

# _chat NAME [work]: session NAME, window cli, in $_t/w/NAME,
# running claude with session id sNAME.
_chat() {
  mkdir -p "$_t/w/$1"
  test -z "${2:-}" || : > "$_t/w/$1/.$2"
  if tmux has-session 2>/dev/null; then
    tmux new-session -d -s "$1" -n cli -c "$_t/w/$1" \
      "FAKE_SID=s$1 exec $FAKE/bin/claude"
  else
    tmux -f /dev/null new-session -d -s "$1" -n cli -c "$_t/w/$1" \
      "FAKE_SID=s$1 exec $FAKE/bin/claude"
  fi
}

# Waits up to 5s for every chat's session file and pane output.
_settle() {
  _n=0
  while test "$_n" -lt 25; do
    _n=$((_n + 1))
    test "$(claude-pane map | wc -l)" -ge "$1" && break
    perl -e 'select undef, undef, undef, 0.2'
  done
  perl -e 'select undef, undef, undef, 0.3'
}

_run() { "$_rev" >/dev/null 2>&1; }
_q="$LOCAL_CONFIG/tmux-revive.queue"
_said() {
  grep -c '^said tmux restarted at [0-9:]* while you were working' \
    "$_t/w/$1/.got" 2>/dev/null
}

_run() { "$_rev" "$@" >/dev/null 2>&1; }
_s="$LOCAL_CONFIG/tmux-revive.saved"
_snap="$LOCAL_CONFIG/tmux-revive.snapshot"
_gone() { tmux kill-server; rm -f "$CLAUDE_CONFIG_DIR"/sessions/*; }
_argv() { grep -c '^argv' "$_t/w/$1/.got" 2>/dev/null; }

# --- snapshot: Claude panes and sessions without one
_given
_chat a work; _chat b; _settle 2
mkdir -p "$_t/w/c"
tmux new-session -d -s c -c "$_t/w/c" /bin/sh
_run
_check "snapshot: the spinning chat working, the idle one not" \
  'grep -q "^a	cli	.*	sa	1$" "$_snap" && grep -q "^b	cli	.*	sb	-$" "$_snap"'
_check "snapshot: a session with no Claude is a session-only row" \
  'grep -q "^c	-	.*/w/c	-	-$" "$_snap"'

# --- crash: the server dies; the next run saves, pings, starts nothing
rm -f "$_t/w/a/.work" "$_t/w/a/.got" "$_t/w/b/.got"
_gone
_run
_check "crash: nothing comes back by itself" \
  '! tmux has-session 2>/dev/null && test "$(_argv a)$(_argv b)" = "" \
    && ! test -s "$FAKE/run-slot.log"'
_check "crash: every row saved with the time" \
  'test "$(cut -f1,4,5 "$_s" | sort | tr "\t\n" ",;")" = \
    "a,sa,1;b,sb,-;c,-,-;" && test "$(cut -f6 "$_s" | sort -u | wc -l)" -eq 1'
_check "crash: one ping, pointing at wt ls" \
  'test "$(wc -l < "$FAKE/notify")" -eq 1 \
    && grep -q "saved 3 session(s), 2 chat(s), 1 mid-turn; nothing restarted: wt ls dormant" \
      "$FAKE/notify"'
_chat d; _settle 1; _run; _run
_check "crash: later snapshots never shrink it, nor ping again" \
  'test "$(wc -l < "$_s")" -eq 3 && test "$(wc -l < "$FAKE/notify")" -eq 1'

# --- start: sessions back, chats only with --agent
grep -v '^c	' "$_s" | _run start
_pa="$(tmux display-message -p -t =a:cli '#{pane_id}' 2>/dev/null)"
_check "start: the sessions are rebuilt, no Claude typed" \
  'tmux has-session -t =a && tmux has-session -t =b \
    && test "$(_argv a)$(_argv b)" = ""'
_check "start: each chat recorded closed in its pane, for a focus" \
  'grep -q "^park sa $_pa a /.*/w/a$" "$FAKE/run-slot.log"'
_check "start: the chats stay saved" 'grep -q "	sa	" "$_s"'
grep '^c	' "$_s" | _run start
_check "start: a session-only row is rebuilt and leaves the list" \
  'tmux has-session -t =c && ! grep -q "^c	" "$_s"'

# --- agent: resumed through run-slot, the mid-turn one told why
_given
_chat a work; _chat b; _settle 2; _run
rm -f "$_t/w/a/.work" "$_t/w/a/.got" "$_t/w/b/.got"
_gone; _run
_out="$("$_rev" start --agent < "$_s")"; _settle 2
_check "agent: both resumed by session id after a run-slot wait" \
  'grep -q "^argv --resume sa tmux restarted while you were working" \
    "$_t/w/a/.got" && grep -qx "argv --resume sb" "$_t/w/b/.got" \
    && grep -q "^wait start revive:a:sa$" "$FAKE/run-slot.log"'
_check "agent: they leave the saved list" '! test -s "$_s"'
printf 'a\tcli\t%s\tsa\t1\n' "$_t/w/a" | _run start --agent
_settle 1
_check "agent: a chat already running is never started twice" \
  'test "$(_argv a)" = 1'

# --- forget
_given
_chat a; _chat b; _settle 2; _run; _gone; _run
_run forget a
_check "forget: drops that session only" \
  '! grep -q "^a	" "$_s" && grep -q "^b	" "$_s"'
_run forget
_check "forget: none named drops the list" '! test -e "$_s"'

echo "$_pass passed, $_fail failed"
test "$_fail" = 0
