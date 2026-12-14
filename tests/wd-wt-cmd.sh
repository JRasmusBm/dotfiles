#!/bin/sh
#
# tests/wd-wt-cmd.sh — scenarios for bin/wd-wt-cmd and its wrappers
# wd-done, wd-cancel, wd-rm, with a fake `wt` on PATH: it logs each
# command and the dir it ran in. Nothing real is touched.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/wd-wt-cmd.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
mkdir -p "$_t/bin" "$_t/wa" "$_t/wb"
cat > "$_t/bin/wt" <<FAKE
#!/bin/sh
case "\$1" in
  ref) case "\$4" in
         r:a) echo "$_t/wa" ;; r:b) echo "$_t/wb" ;;
         *) echo "wt ref: \$4: not a ref" >&2; exit 1 ;;
       esac ;;
  *) echo "\$* | \$(pwd -P)" >> "$_t/log"
     test "\$(basename "\$(pwd)")" != wb ;;
esac
FAKE
chmod +x "$_t/bin/wt"
export PATH="$_t/bin:$PATH"
_c="$_root/bin/wd-wt-cmd"
_wa="$(cd "$_t/wa" && pwd -P)" _wb="$(cd "$_t/wb" && pwd -P)"

_pass=0 _fail=0
_check() {
  if eval "$2"; then _pass=$((_pass + 1)); echo "ok   $1"
  else _fail=$((_fail + 1)); echo "FAIL $1"; fi
}

_check "no wt command: usage, exit 2, nothing run" \
  '! "$_c" -- r:a > /dev/null && ! test -e "$_t/log"'
_check "no refs: help, nothing run" \
  '"$_c" done . < /dev/null | grep -q "wd wt-cmd" && ! test -e "$_t/log"'
_check "dry run: ref, path and command, nothing run" \
  '"$_c" -n w8 --on ci -- r:a | grep -qx "r:a	$_t/wa	wt .w8. .--on. .ci." &&
   ! test -e "$_t/log"'
"$_c" w8 "two words" -- r:a > /dev/null
_check "args after the verb reach wt whole, from the ref's worktree" \
  'grep -qx "w8 two words | $_wa" "$_t/log"'
: > "$_t/log"
printf 'r:a\nbad\nr:b\n' | "$_c" done . > "$_t/out" 2> "$_t/err"
_check "piped refs: wt runs in each one's worktree" \
  'grep -qx "done . | $_wa" "$_t/log" && grep -qx "done . | $_wb" "$_t/log"'
_check "unknown ref or a refusal: exit 1, the rest still go" \
  '! printf "r:a\nbad\nr:b\n" | "$_c" done . >/dev/null 2>&1 &&
   grep -q "r:a" "$_t/out" && grep -q "bad: not a ref" "$_t/err" &&
   grep -q "r:b: wt .done. .\.. failed" "$_t/err"'
for _v in done cancel rm; do
  : > "$_t/log"
  "$_root/bin/wd-$_v" r:a > /dev/null
  echo r:a | "$_root/bin/wd-$_v" > /dev/null
  _check "wd $_v: wt $_v . in the worktree, ref as arg or piped" \
    'test "$(grep -cx "$_v . | $_wa" "$_t/log")" -eq 2'
done
: > "$_t/log"
"$_root/bin/wd-done" -n r:a > /dev/null
_check "a wrapper passes --dry-run through" '! test -s "$_t/log"'

echo "$_pass passed, $_fail failed"
test "$_fail" -eq 0
