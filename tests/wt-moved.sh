#!/bin/sh
#
# tests/wt-moved.sh — bin/wt-moved (`wt moved`): one day's started,
# shipped and cancelled tickets, by topic, filtered, as TSV and piped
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
# Two pages.
cat > "$_t/linear" <<'X'
#!/usr/bin/env python3
import json, os, sys
b = sys.stdin.read()
open(os.environ["LOCAL_CONFIG"] + "/bodies", "a").write(b + "\n")
v = json.loads(b)["variables"]
n = lambda i, s=None, c=None, x=None: {
    "identifier": i, "startedAt": s, "completedAt": c, "canceledAt": x,
    "team": i.split("-")[0]}
p1 = [n("X-1", "2026-12-10T08:00:00.000Z", "2026-12-10T15:00:00.000Z"),
      n("X-2", "2026-12-01T08:00:00.000Z", "2026-12-09T23:30:00.000Z")]
p2 = [n("X-3", "2026-12-09T10:00:00.000Z"),
      n("X-4", "2026-11-30T10:00:00.000Z", None,
        "2026-12-10T10:00:00.000Z"),
      n("RAS-1", "2026-12-10T08:00:00.000Z", "2026-12-10T15:00:00.000Z")]
skip = v["f"].get("team", {}).get("key", {}).get("nin", [])
keep = lambda ns: [{k: x[k] for k in x if k != "team"} for x in ns
                   if x["team"] not in skip]
more = v["a"] is None
print(json.dumps({"data": {"issues": {
    "nodes": keep(p1 if more else p2),
    "pageInfo": {"hasNextPage": more, "endCursor": "c1"}}}}))
X
chmod +x "$_t/linear"

_check "day: each movement's total; a ticket counts in each it made" \
  'test "$(_m 2026-12-10)" = "$(printf "started    1\nshipped    2\ncancelled  1")"'
_check "day: one query, local midnight to midnight, mine, paged" \
  '_b="$(head -1 "$LOCAL_CONFIG/bodies")" \
    && test "$(wc -l < "$LOCAL_CONFIG/bodies")" -eq 2 \
    && echo "$_b" | grep -qF "\"gte\": \"2026-12-09T22:00:00.000Z\", \"lt\": \"2026-12-10T22:00:00.000Z\"" \
    && echo "$_b" | grep -qF "\"isMe\": {\"eq\": true}" \
    && echo "$_b" | grep -qF "\"team\": {\"key\": {\"nin\": [\"RAS\"]}}" \
    && echo "$_b" | grep -qF "\"canceledAt\": {" \
    && tail -1 "$LOCAL_CONFIG/bodies" | grep -qF "\"a\": \"c1\""'
_check "day: --by topic indents its topics, other for none" \
  '_m 2026-12-10 --by topic | grep -qx "  topic  Threads 2" \
    && _m 2026-12-10 --by topic | grep -qx "  topic  other 1"'
_check "filter: bare prefix, t: and initials widen; -FILTER excludes" \
  'test "$(_m 2026-12-10 thr | head -2 | tr -s " " | tr "\n" ";")" \
      = "started 1;shipped 2;" \
    && _m 2026-12-10 t:tool other | grep -qx "cancelled  1" \
    && _m 2026-12-10 -other | grep -qx "cancelled  0"'
_check "filter: a bare name naming no topic, or another dim, is refused" \
  '! wt-moved 2026-12-10 nope >/dev/null 2>&1 \
    && _m 2026-12-10 nope | grep -q "topics: Threads, Tooling, other" \
    && ! wt-moved 2026-12-10 board:x >/dev/null 2>&1'
_check "tsv: movement dim value count, totals and topics" \
  'test "$(wt-moved 2026-12-10 --tsv --by topic | tr "\t\n" ":;")" \
    = "started:total:all:1;started:topic:Threads:1;shipped:total:all:2;shipped:topic:Threads:2;cancelled:total:all:1;cancelled:topic:other:1;"'
_check "piped: the counted ticket ids" \
  'test "$(wt-moved 2026-12-10 | tr "\n" " ")" = "X-1 X-2 X-4 "'
_check "history: --days N, one row per day, newest first, zeros kept" \
  'test "$(_m 2026-12-10 --days 3 | tr -s " " | tr "\n" ";")" \
    = "day started shipped cancelled;2026-12-10 1 2 1;2026-12-09 1 0 0;2026-12-08 0 0 0;"'
_check "history: FROM..TO the same, either way round" \
  'test "$(_m 2026-12-08..2026-12-10)" = "$(_m 2026-12-10 --days 3)" \
    && test "$(_m 2026-12-10..2026-12-08)" = "$(_m 2026-12-10 --days 3)"'
_check "history: --weeks N buckets by ISO week from its Monday" \
  'test "$(_m 2026-12-10 --weeks 2 | tr -s " " | tr "\n" ";")" \
    = "week started shipped cancelled;2026-12-07 2 2 1;2026-11-30 2 0 0;" \
    && grep -qF "\"gte\": \"2026-11-29T22:00:00.000Z\", \"lt\": \"2026-12-13T22:00:00.000Z\"" \
      "$LOCAL_CONFIG/bodies"'
_check "history: --by topic per movement under its row; tsv a bucket" \
  '_m 2026-12-10 --days 2 --by topic | grep -qx "  shipped    Threads 2" \
    && wt-moved 2026-12-10 --days 2 --tsv \
      | grep -qx "2026-12-09	started	total	all	1"'
_check "day: yesterday and -N count back from today" \
  ': > "$LOCAL_CONFIG/bodies" && wt-moved yesterday >/dev/null \
    && wt-moved -1 >/dev/null \
    && _y="$(date -v-1d +%Y-%m-%d)T" \
    && test "$(grep -c "\"lt\": \"$_y" "$LOCAL_CONFIG/bodies")" -eq 4'

echo "$_pass passed, $_fail failed"
test "$_fail" -eq 0
