#!/bin/sh
#
# tests/wd-park.sh — bin/wd-park against a fake `wt` (two units:
# wt1:r/ras-1-foo idle, wt1:r/bar working) and a fake `run-slot`
# that logs its args and answers as `run-slot close NAME...` does.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/wdp.XXXX)"
trap 'rm -rf "$_t"' EXIT
mkdir -p "$_t/bin"
export PATH="$_t/bin:$_root/bin:$PATH" LOG="$_t/log"
cat > "$_t/bin/wt" <<'X'
#!/bin/sh
echo "$1" >> "$LOG.wt"
case "$1 $2" in
  "ls --refs")
    shift 2
    for f in "$@"; do
      case "$f" in
        idle|ras-1|ras-1-*) echo wt1:r/ras-1-foo ;;
        working) echo wt1:r/bar ;;
      esac
    done ;;
  "ref --field")
    test $# -gt 3 || set -- "$@" $(cat)
    rc=0
    for r in $(printf '%s\n' "$@" | tail -n +4); do
      case "$r" in
        wt1:r/*) echo "${r#wt1:r/}" ;;
        *) echo "wt ref: $r: not a ref" >&2; rc=1 ;;
      esac
    done
    exit $rc ;;
esac
X
cat > "$_t/bin/run-slot" <<'X'
#!/bin/sh
echo "$*" >> "$LOG"
shift
test "$1" = -n && shift
for n in "$@"; do
  case "$n" in
    bar) printf 'keep\tbar\tbusy\n' ;;
    *) printf 'close\t%s\t%%1 idle 5m 900 MB ctx 1 worst 0\n' "$n" ;;
  esac
done
X
chmod +x "$_t/bin/"*

_pass=0 _fail=0
_check() {
  if eval "$2"; then _pass=$((_pass + 1)); echo "ok   $1"
  else _fail=$((_fail + 1)); echo "FAIL $1"; fi
}

_out="$(wd park </dev/null)"
_check "no args: every idle unit is parked" \
  'test "$(cat "$LOG")" = "close ras-1-foo" \
    && test "$_out" = "parked	ras-1-foo: %1 idle 5m 900 MB"'
: > "$LOG"
_out="$(printf 'wt1:r/bar\twhatever\n' | wd park)"
_check "piped refs: a working unit is skipped, with why" \
  'test "$_out" = "skipped	bar: busy"'
: > "$LOG"
_out="$(wd park RAS-1 nope </dev/null)"; _rc=$?
_check "a ticket finds its unit; an unknown one is skipped, exit 1" \
  'test "$_rc" = 1 && grep -qx "close ras-1-foo" "$LOG" \
    && printf "%s\n" "$_out" | grep -qx "skipped	nope: no such unit"'
: > "$LOG"
_out="$(wd park -n wt1:r/ras-1-foo </dev/null)"
_check "--dry-run: run-slot -n, would park" \
  'grep -qx "close -n ras-1-foo" "$LOG" \
    && printf "%s\n" "$_out" | grep -q "^would park	ras-1-foo"'
: > "$LOG"; : > "$LOG.wt"
_out="$(printf 'wt1:r/ras-1-foo\nwt1:r/bar\n' | wd park)"
_check "piped refs: one wt ref call for all of them" \
  'test "$(grep -c ref "$LOG.wt")" = 1 \
    && grep -qx "close bar ras-1-foo" "$LOG"'
_out="$(: | wd park)"
_check "an empty pipe parks nothing" 'test -z "$_out"'

echo "$_pass passed, $_fail failed"
test "$_fail" = 0
