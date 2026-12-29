#!/bin/sh
#
# tests/docker-slot.sh [SCRIPT] — scenarios for bin/docker-slot's
# reap, prune, out, linger, hook and shim against fake docker, tmux and
# pgrep. Nothing real is touched: LOCAL_CONFIG is a temp dir, the
# fakes come first on PATH. macOS only (BSD date, like docker-slot).
# SCRIPT defaults to this checkout's bin/docker-slot; pass another to
# compare.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_slot="${1:-$_root/bin/docker-slot}"
_t="$(mktemp -d)"
trap 'rm -rf "$_t"' EXIT
export FAKE="$_t/fake" LOCAL_CONFIG="$_t/cfg"
mkdir -p "$FAKE/bin"

# docker: rows in st/ps (id|owner label|name|compose project|compose
# dir|state|image, id = name); removals, stops and quits in calls.
cat > "$FAKE/bin/docker" <<'X'
#!/bin/sh
st="$FAKE/st"
case "$1" in
  info) test -f "$st/up"; exit ;;
  ps) cat "$st/ps" 2>/dev/null ;;
  rm) eval "n=\${$#}"; echo "rm $n" >> "$FAKE/calls"
    awk -F'|' -v n="$n" '$1 != n && $3 != n' "$st/ps" > "$st/ps.n"
    mv "$st/ps.n" "$st/ps" ;;
  stop) echo "stop $2" >> "$FAKE/calls"
    awk -F'|' -v OFS='|' -v n="$2" '
      $1 == n || $3 == n { $6 = "exited" } 1' \
      "$st/ps" > "$st/ps.n"
    mv "$st/ps.n" "$st/ps" ;;
  inspect) echo 2020-01-01T00:00:00Z ;;
  run) echo "$*" >> "$FAKE/calls" ;;
  container) # inspect -f F ID: the --rm mark, or row ID's name
    case "$4" in *Labels*) test ! -f "$st/rmlabel" || echo 1; exit ;; esac
    awk -F'|' -v n="$5" '
      $1 == n || $3 == n { print "/" $3 }' "$st/ps" ;;
  desktop) test "$2" != stop || { echo quit >> "$FAKE/calls"; rm -f "$st/up"; } ;;
esac
exit 0
X
# tmux: st/notmux = no process (pgrep fails too), st/hung = a server
# that doesn't answer; else st/sessions.
cat > "$FAKE/bin/tmux" <<'X'
#!/bin/sh
test ! -f "$FAKE/st/notmux" && test ! -f "$FAKE/st/hung" || exit 1
test "$1" = list-sessions && cat "$FAKE/st/sessions"
X
cat > "$FAKE/bin/pgrep" <<'X'
#!/bin/sh
case "$*" in *tmux*) test ! -f "$FAKE/st/notmux" ;; *) exit 1 ;; esac
X
for _c in curl:1 sleep:0 osascript:0 footprint:0; do
  printf '#!/bin/sh\nexit %s\n' "${_c#*:}" > "$FAKE/bin/${_c%:*}"
done
chmod +x "$FAKE/bin"/*
export PATH="$FAKE/bin:$PATH" DOCKER_SLOT_GRACE=0
unset TMUX_PANE CLAUDECODE DOCKER_SLOT_OWNER

_d="$LOCAL_CONFIG/docker-slot"
_now="$(date +%s)"
_pass=0 _fail=0

# _given: fresh state, Docker up, prune not due, sessions "other".
_given() {
  rm -rf "$LOCAL_CONFIG" "$FAKE/st" "$FAKE/calls"
  mkdir -p "$FAKE/st" "$_d/in" "$_d/agent" "$_d/tmux"
  : > "$FAKE/st/up"
  : > "$FAKE/st/ps"
  : > "$FAKE/calls"
  echo other > "$FAKE/st/sessions"
  echo "$_now" > "$_d/last-prune"
}
_row() { echo "$1|$2|$1|||$3|img" >> "$FAKE/st/ps"; }
# _agent OWNER: an agent last seen in its own tmux session.
_agent() { echo tmux > "$_d/agent/$1"; : > "$_d/tmux/$1"; }
_in() { echo "$((_now + $2))" > "$_d/in/$1"; }
_reap() { "$_slot" reap >/dev/null 2>&1; }

# _then NAME [has|lacks LINE]...: check the calls log.
_then() {
  _n="$1" _ok=1
  shift
  while test $# -gt 0; do
    _h=0
    grep -qxF "$2" "$FAKE/calls" && _h=1
    case "$1$_h" in has0|lacks1) _ok=''; _why="$1 '$2'" ;; esac
    shift 2
  done
  if test -n "$_ok"; then _pass=$((_pass + 1)); echo "ok   $_n"
  else
    _fail=$((_fail + 1))
    echo "FAIL $_n: $_why; calls: $(tr '\n' ';' < "$FAKE/calls")"
  fi
}

_given; : > "$FAKE/st/notmux"; _agent a; _in a -60
_row a a running
_reap
_then "no tmux, agent DB running, check-in expired: kept, Docker quits" \
  lacks 'rm a' has quit
test ! -f "$_d/in/a" || _then "  ... and the check-in ends" has never

_given; : > "$FAKE/st/notmux"; _agent a; _in a 600
_row a a running
_reap
_then "no tmux, agent checked in: kept, Docker stays" \
  lacks 'rm a' lacks quit
test -f "$_d/in/a" || _then "  ... and the check-in stays" has never

_given; : > "$FAKE/st/notmux"; _agent a
_row a a exited
_reap
_then "no tmux, stopped DB of an owner last seen in tmux: kept" \
  lacks 'rm a' has quit

_given; : > "$FAKE/st/notmux"; _row x '' running
_reap
_then "no tmux, unowned container: not stopped, Docker quits" \
  lacks 'stop x' has quit

_given; : > "$FAKE/st/notmux"; _agent a; _in a -60
_row a a running
_reap; _reap
rm "$FAKE/st/notmux"; echo a > "$FAKE/st/sessions"; : > "$FAKE/st/up"
_reap
_then "tmux back with the session: its DB kept" lacks 'rm a'
test -f "$_d/agent/a" || _then "  ... and its agent mark" has never

_given; : > "$FAKE/st/notmux"; _agent a
_row a a exited
rm -f "$_d/last-prune"
_reap
_then "no tmux, prune: a stopped DB of an owner last seen in tmux stays" \
  lacks 'rm a'

_given; _agent a; _in a -60
_row a a running
_reap
_then "tmux answers, owner gone: removed" has 'rm a'

_given; echo a > "$FAKE/st/sessions"; _agent a; _in a -60
_row a a running
_reap
_then "tmux answers, agent's check-in expired: stopped, data kept, quits" \
  has 'stop a' lacks 'rm a' has quit

_given; echo a > "$FAKE/st/sessions"; _agent a; _in a 600
_row a a running
_reap
_then "agent checked in: kept, Docker stays" \
  lacks 'stop a' lacks 'rm a' lacks quit

# _shared: a's container db (id c0ffee), b recorded by its exec; both
# sessions live.
_shared() {
  _given
  printf 'a\nb\n' > "$FAKE/st/sessions"
  _agent a; _agent b
  echo "c0ffee|a|db|||running|img" >> "$FAKE/st/ps"
  DOCKER_SLOT_OWNER=b "$_slot" docker exec -i -e K=V "${1:-db}" psql \
    2>/dev/null
}

_shared; _in a -60; _in b 600
_reap
_then "shared, creator's check-in expired, a user's not: kept" \
  lacks 'stop db' lacks 'rm db' lacks quit

_shared; _in b 600
"$_slot" out a
_then "shared, creator out: not removed" lacks 'rm c0ffee'
echo b > "$FAKE/st/sessions"
_reap
_then "  ... nor when its session ends" lacks 'rm db' lacks 'stop db'
_in b -60
_reap
_then "  ... stopped when the last user's check-in ends" \
  has 'stop db' lacks 'rm db' has quit
echo other > "$FAKE/st/sessions"; : > "$FAKE/st/up"
_reap
_then "  ... removed once all are gone" has 'rm db'

_shared; _in a 600
"$_slot" out b
_then "shared, a user out: not removed" lacks 'rm c0ffee'

_shared c0ffee; _in a -60; _in b 600
_reap
_then "shared, used by its id: kept" lacks 'stop db' lacks 'rm db'

_given; echo b > "$FAKE/st/sessions"; _agent b
_row x '' running
DOCKER_SLOT_OWNER=b "$_slot" docker start x 2>/dev/null
_reap
_then "unowned container, a user checked in: kept" lacks 'stop x'
"$_slot" out b
_then "  ... and that user's out doesn't remove it" lacks 'rm x'

_shared
sed 's/|a|db/|user|db/' "$FAKE/st/ps" > "$FAKE/st/ps.n"
mv "$FAKE/st/ps.n" "$FAKE/st/ps"
_in user -60; _in b -60
_reap
_then "shared, made by user, whose check-in expired: a user's data kept" \
  has 'stop db' lacks 'rm db' lacks 'rm c0ffee'
: > "$FAKE/st/up"
"$_slot" out b
_then "  ... removed when that user is out" has 'rm c0ffee'

# _is NAME GOT WANT
_is() {
  if test "$2" = "$3"; then _pass=$((_pass + 1)); echo "ok   $1"
  else _fail=$((_fail + 1)); echo "FAIL $1: got '$2', want '$3'"; fi
}

# linger: cut an agent's own check-in, not the time it asked for.
_left() { read -r _u < "$_d/in/$1"; echo $(((_u - _now + 30) / 60)); }
_given; _agent a; _in a 1700
"$_slot" linger a
_is "linger: an agent's check-in cut to 15 min" "$(_left a)" 15
"$_slot" in a --ttl 1500 2>/dev/null
echo tmux > "$_d/agent/a"
"$_slot" linger a
_is "linger: time asked for with --ttl stays" "$(_left a)" 25

# hook, shim: a docker command renews a check-in, no other does.
_hook() {
  printf '{"tool_input":{"command":"%s"}}' "$1" \
    | DOCKER_SLOT_OWNER=a "$_slot" hook 2>/dev/null
}
_given; _agent a; _in a 600
_hook "git status"
_is "hook: another command doesn't renew" "$(_left a)" 10
_hook "docker-slot"
_is "hook: nor does looking at docker-slot" "$(_left a)" 10
_hook "docker ps"
_is "hook: a docker command renews" "$(_left a)" 30
rm "$_d/in/a"; _hook "docker ps"
_is "hook: a docker command checks in" "$(_left a)" 30
# The socket answers: the fast path.
printf '#!/bin/sh\necho OK\n' > "$FAKE/bin/curl"
_in a 1200; _hook "docker ps"
_is "hook: renews with over half left too" "$(_left a)" 30
_in a 1200; CLAUDECODE=1 DOCKER_SLOT_OWNER=a "$_slot" docker ps >/dev/null
_is "shim: renews with over half left too" "$(_left a)" 30
_in a 3000; _hook "docker ps"
_is "hook: never shortens" "$(_left a)" 50
printf '#!/bin/sh\nexit 1\n' > "$FAKE/bin/curl"

# run -d --rm: --rm dropped, done by stop; a foreground one's stays.
_ran() {
  : > "$FAKE/calls"
  DOCKER_SLOT_OWNER=a "$_slot" docker "$@" 2>/dev/null
  grep '^run' "$FAKE/calls"
}
_o='run --label docker-slot.owner=a'
_m="$_o --label docker-slot.rm=1"
_given
_is "run -d --rm: without --rm, marked" \
  "$(_ran run -d --rm --name x -e A=b img cmd --rm)" \
  "$_m -d --name x -e A=b img cmd --rm"
_is "container run -itd -p P --rm" \
  "$(_ran container run -itd -p 1:1 --rm img)" "$_m -itd -p 1:1 img"
_is "run --rm in the foreground: as is" \
  "$(_ran run --rm -it img -d)" "$_o --rm -it img -d"
_is "run -d, --rm in its command: as is" \
  "$(_ran run -d --name d img --rm)" "$_o -d --name d img --rm"
: > "$FAKE/st/rmlabel"; _row x a running; : > "$FAKE/calls"
DOCKER_SLOT_OWNER=a "$_slot" docker stop x 2>/dev/null
_then "stop of a marked one removes it" has 'stop x' has 'rm x'

_given; : > "$FAKE/st/hung"; _agent a; _in a -60
_row a a running
_reap
_then "tmux hung, agent DB running: kept, Docker stays" \
  lacks 'rm a' lacks quit

_given; : > "$FAKE/st/hung"; _agent a
_row a a exited
_reap
_then "tmux hung, nothing running: kept, Docker quits" \
  lacks 'rm a' has quit

_given; _in u -60
_row u u running
_reap
_then "human check-in expired: removed (TTL, not tmux)" has 'rm u'

echo "$_pass passed, $_fail failed"
test "$_fail" = 0
