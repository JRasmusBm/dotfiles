#!/bin/sh
#
# tests/wd-done.sh — scenarios for bin/wd-done with a fake `wt` on
# PATH: it logs each `wt done` and the dir it ran in. Nothing real
# is touched.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/wd-done.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
mkdir -p "$_t/bin" "$_t/wa" "$_t/wb"
cat > "$_t/bin/wt" <<FAKE
#!/bin/sh
case "\$1" in
  ref) case "\$4" in
         r:a) echo "$_t/wa" ;; r:b) echo "$_t/wb" ;;
         *) echo "wt ref: \$4: not a ref" >&2; exit 1 ;;
       esac ;;
  done) echo "\$2 \$(pwd -P)" >> "$_t/log"
        test "\$(basename "\$(pwd)")" != wb ;;
esac
FAKE
chmod +x "$_t/bin/wt"
export PATH="$_t/bin:$PATH"
_d="$_root/bin/wd-done"

_pass=0 _fail=0
_check() {
  if eval "$2"; then _pass=$((_pass + 1)); echo "ok   $1"
  else _fail=$((_fail + 1)); echo "FAIL $1"; fi
}

_check "no refs: help, nothing done" \
  '"$_d" < /dev/null | grep -q "wd done" && ! test -e "$_t/log"'
_check "dry run: ref and path, nothing done" \
  'test "$("$_d" -n r:a)" = "r:a	$_t/wa" && ! test -e "$_t/log"'
printf 'r:a\nbad\nr:b\n' | "$_d" > "$_t/out" 2> "$_t/err"
_check "piped: wt done . runs in each ref's worktree" \
  'grep -qx ". $(cd "$_t/wa" && pwd -P)" "$_t/log" &&
   grep -qx ". $(cd "$_t/wb" && pwd -P)" "$_t/log"'
_check "unknown ref or a refusal: exit 1, the rest still go" \
  '! printf "r:a\nbad\nr:b\n" | "$_d" >/dev/null 2>&1 &&
   grep -q "r:a" "$_t/out" && grep -q "bad: not a ref" "$_t/err" &&
   grep -q "r:b: not done" "$_t/err"'

echo "$_pass passed, $_fail failed"
test "$_fail" -eq 0
