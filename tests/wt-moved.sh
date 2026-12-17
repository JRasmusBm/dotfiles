#!/bin/sh
#
# tests/wt-moved.sh — bin/wt-moved (`wt moved`): one day's started,
# cancelled and shipped tickets, by topic, filtered, as TSV and piped
# ids; history per day and per ISO week. Linear is a fake that pages
# a fixture and logs each request; local time is UTC+2. A temp
# LOCAL_CONFIG, nothing real touched.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/wmv.XXXX)"
test -n "${KEEP:-}" && echo "$_t" || trap 'rm -rf "$_t"' EXIT
export LOCAL_CONFIG="$_t/cfg" HOME="$_t/home" TZ=Etc/GMT-2 \
  PRIO_LINEAR_CMD="$_t/linear"
export PATH="$_root/bin:$PATH"
mkdir -p "$LOCAL_CONFIG" "$HOME"

_pass=0 _fail=0
_check() {
  if eval "$2"; then _pass=$((_pass + 1)); echo "ok   $1"
  else _fail=$((_fail + 1)); echo "FAIL $1"; fi
}
_m() { wt-moved "$@" --view 2>&1; }

printf 't1\tThreads\tlabel:t\nt2\tTooling\tlabel:o\n' \
  > "$LOCAL_CONFIG/topics"
printf 'X-1\tt1\nX-2\tt1\nX-3\tt2\n' > "$LOCAL_CONFIG/topics.tickets"
# Wed 2026-12-09 and Thu 12-10 local. X-1 started and shipped on the
# 10th; X-2 shipped at 23:30Z on the 9th, the 10th locally; X-3
# started on the 9th; X-4 (no topic) cancelled on the 10th, started
# on Mon 11-30. RAS-1 (my tooling) shipped on the 10th: never counts.
# X-5 (no topic) went live on Tue 12-08 and was Done on the 9th, its
# history two pages; X-6 went live on the 8th, then was reopened.
# Two pages.
cat > "$_t/linear" <<'X'
#!/usr/bin/env python3
import json, os, sys
b = sys.stdin.read()
open(os.environ["LOCAL_CONFIG"] + "/bodies", "a").write(b + "\n")
v = json.loads(b)["variables"]
h = lambda *e, more=False: {
    "nodes": [{"createdAt": t, "toState": {"name": s}} for t, s in e],
    "pageInfo": {"hasNextPage": more, "endCursor": "h1"}}
if "issue(id" in json.loads(b)["query"]:
    print(json.dumps({"data": {"issue": {"history": h(
        ("2026-12-08T09:00:00.000Z", "Needs live verification"),
        ("2026-12-01T08:00:00.000Z", "In Progress"))}}}))
    sys.exit()
n = lambda i, s=None, c=None, x=None, st=None, hi=None: {
    "id": i, "identifier": i, "startedAt": s, "completedAt": c,
    "canceledAt": x, "state": {"name": st or ("Done" if c else "Todo")},
    "history": hi or h(), "team": i.split("-")[0]}
p1 = [n("X-1", "2026-12-10T08:00:00.000Z", "2026-12-10T15:00:00.000Z"),
      n("X-2", "2026-12-01T08:00:00.000Z", "2026-12-09T23:30:00.000Z")]
p2 = [n("X-3", "2026-12-09T10:00:00.000Z"),
      n("X-4", "2026-11-30T10:00:00.000Z", None,
        "2026-12-10T10:00:00.000Z"),
      n("RAS-1", "2026-12-10T08:00:00.000Z", "2026-12-10T15:00:00.000Z"),
      n("X-5", "2026-12-01T08:00:00.000Z", "2026-12-09T09:00:00.000Z",
        hi=h(("2026-12-09T09:00:00.000Z", "Done"),
             ("2026-12-08T16:00:00.000Z", "Needs announcement"),
             more=True)),
      n("X-6", "2026-12-01T08:00:00.000Z", st="In Progress",
        hi=h(("2026-12-08T12:00:00.000Z", "In Progress"),
             ("2026-12-08T09:00:00.000Z", "Needs live verification")))]
skip = v["f"].get("team", {}).get("key", {}).get("nin", [])
keep = lambda ns: [{k: x[k] for k in x if k != "team"} for x in ns
                   if x["team"] not in skip]
more = v["a"] is None
print(json.dumps({"data": {"issues": {
    "nodes": keep(p1 if more else p2),
    "pageInfo": {"hasNextPage": more, "endCursor": "c1"}}}}))
X
chmod +x "$_t/linear"

_check "default: --days 7 ending today, topics; --totals the days only" \
  ': > "$LOCAL_CONFIG/bodies" && _m >/dev/null \
    && grep -qF "\"lt\": \"$(date +%Y-%m-%d)T22" "$LOCAL_CONFIG/bodies" \
    && grep -qF "\"gte\": \"$(date -v-7d +%Y-%m-%d)T22" "$LOCAL_CONFIG/bodies" \
    && test "$(_m 2026-12-10 | grep -c "^2026-12")" -eq 7 \
    && _m 2026-12-10 | grep -q "^  Threads" \
    && test "$(_m 2026-12-10 --total)" = "$(_m 2026-12-10 --totals)" \
    && ! _m 2026-12-10 --totals | grep -q "^  "'
: > "$LOCAL_CONFIG/bodies"
_check "day: one row, each movement's total; a ticket in each it made" \
  'test "$(_m 2026-12-10 --days 1 --totals | tr -s " " | tr "\n" ";")" \
    = "day started cancelled shipped;2026-12-10 1 1 2;"'
_check "day: one issues query, local midnight to midnight, mine, paged" \
  '_b="$(head -1 "$LOCAL_CONFIG/bodies")" \
    && test "$(grep -c "issues(" "$LOCAL_CONFIG/bodies")" -eq 2 \
    && echo "$_b" | grep -qF "\"gte\": \"2026-12-09T22:00:00.000Z\", \"lt\": \"2026-12-10T22:00:00.000Z\"" \
    && echo "$_b" | grep -qF "\"isMe\": {\"eq\": true}" \
    && echo "$_b" | grep -qF "\"team\": {\"key\": {\"nin\": [\"RAS\"]}}" \
    && echo "$_b" | grep -qF "\"canceledAt\": {" \
    && grep -qF "\"a\": \"c1\"" "$LOCAL_CONFIG/bodies"'
_check "day: topics by default, a row each, counts in movement columns" \
  'test "$(_m 2026-12-10 --days 1)" = "$(printf "%s\n" \
    "day         started  cancelled  shipped" \
    "2026-12-10        1          1        2" \
    "  Threads         1          0        2" \
    "  other           0          1        0")"'
_check "filter: bare prefix, t: and initials widen; -FILTER excludes" \
  '_m 2026-12-10 --days 1 --totals thr | tr -s " " | grep -qx "2026-12-10 1 0 2" \
    && _m 2026-12-10 --days 1 --totals t:tool other | tr -s " " | grep -qx "2026-12-10 0 1 0" \
    && _m 2026-12-10 --days 1 --totals -other | tr -s " " | grep -qx "2026-12-10 1 0 2"'
_check "filter: a bare name naming no topic, or another dim, is refused" \
  '! wt-moved 2026-12-10 nope >/dev/null 2>&1 \
    && _m 2026-12-10 nope | grep -q "topics: Threads, Tooling, other" \
    && ! wt-moved 2026-12-10 board:x >/dev/null 2>&1'
_check "tsv: movement dim value count, totals and topics" \
  'test "$(wt-moved 2026-12-10 --days 1 --tsv | tr "\t\n" ":;")" \
    = "2026-12-10:started:total:all:1;2026-12-10:started:topic:Threads:1;2026-12-10:cancelled:total:all:1;2026-12-10:cancelled:topic:other:1;2026-12-10:shipped:total:all:2;2026-12-10:shipped:topic:Threads:2;"'
_check "piped: the counted ticket ids" \
  'test "$(wt-moved 2026-12-10 --days 1 | tr "\n" " ")" = "X-1 X-2 X-4 "'
_check "history: --days N, one row per day, newest first, zeros kept" \
  'test "$(_m 2026-12-10 --days 3 --totals | tr -s " " | tr "\n" ";")" \
    = "day started cancelled shipped;2026-12-10 1 1 2;2026-12-09 1 0 0;2026-12-08 0 0 1;"'
_check "history: FROM..TO the same, either way round" \
  'test "$(_m 2026-12-08..2026-12-10)" = "$(_m 2026-12-10 --days 3)" \
    && test "$(_m 2026-12-10..2026-12-08)" = "$(_m 2026-12-10 --days 3)"'
_check "shipped: the day it went live, not the day it was Done" \
  ': > "$LOCAL_CONFIG/bodies" \
    && test "$(wt-moved 2026-12-09 --days 2 | tr "\n" " ")" = "X-3 X-5 " \
    && test "$(_m 2026-12-09 --days 2 --totals | tr -s " " | tr "\n" ";")" \
      = "day started cancelled shipped;2026-12-09 1 0 0;2026-12-08 0 0 1;" \
    && grep -qF "\"completedAt\": {\"gte\": \"2026-12-07T22" \
      "$LOCAL_CONFIG/bodies" \
    && grep -qF "\"h\": \"h1\"" "$LOCAL_CONFIG/bodies"'
_check "history: --weeks N buckets by ISO week from its Monday" \
  'test "$(_m 2026-12-10 --weeks 2 --totals | tr -s " " | tr "\n" ";")" \
    = "week started cancelled shipped;2026-12-07 2 1 3;2026-11-30 4 0 0;" \
    && grep -qF "\"gte\": \"2026-11-29T22:00:00.000Z\", \"lt\": \"2026-12-13T22:00:00.000Z\"" \
      "$LOCAL_CONFIG/bodies"'
_check "history: topic rows under each bucket; tsv a bucket" \
  'test "$(_m 2026-12-10 --days 2 | tr -s " " | tr "\n" ";")" \
    = "day started cancelled shipped;2026-12-10 1 1 2; Threads 1 0 2; other 0 1 0;2026-12-09 1 0 0; Tooling 1 0 0;" \
    && wt-moved 2026-12-10 --days 2 --tsv \
      | grep -qx "2026-12-09	started	total	all	1"'
# _tty CMD...: CMD's output with its stdout a terminal.
_tty() {
  python3 -c 'import os, pty, subprocess as s, sys
m, t = pty.openpty()
p = s.Popen(sys.argv[1:], stdout=t)
os.close(t)
b = b""
while True:
    try:
        c = os.read(m, 4096)
    except OSError:
        break
    if not c:
        break
    b += c
p.wait()
print(b.decode())' "$@"
}
_e="$(printf "\033")"
_check "color: day rows bold yellow, topic zeros dim, only on a terminal" \
  '_o="$(_tty wt-moved 2026-12-10 --days 1)" \
    && _y="$_e\[1;38;5;221m" \
    && echo "$_o" | grep -q "^${_y}2026-12-10$_e.*${_y}        1$_e.*${_y}      2" \
    && echo "$_o" | grep -q "^  Threads  .*      1  $_e\[2m        0$_e\[0m        2" \
    && echo "$_o" | grep -q "^$_e\[2mday" \
    && ! echo "$_o" | grep -q "$_e\[3[126]" \
    && ! NO_COLOR=1 _tty wt-moved 2026-12-10 | grep -q "$_e" \
    && ! _tty wt-moved 2026-12-10 --tsv | grep -q "$_e" \
    && ! _m 2026-12-10 --days 1 | grep -q "$_e"'
_check "day: yesterday and -N count back from today" \
  ': > "$LOCAL_CONFIG/bodies" && wt-moved yesterday >/dev/null \
    && wt-moved -1 >/dev/null \
    && _y="$(date -v-1d +%Y-%m-%d)T" \
    && test "$(grep -c "\"lt\": \"$_y" "$LOCAL_CONFIG/bodies")" -eq 4'

echo "$_pass passed, $_fail failed"
test "$_fail" -eq 0
