#!/bin/sh
#
# tests/wd-sel.sh — scenarios for bin/wd-sel: a fake `wt` resolves
# refs, fzf runs in --filter mode (no UI) through FZF_DEFAULT_OPTS,
# and a fake wd-echo subcommand shows what it got. Nothing real.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/wd-sel.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
mkdir -p "$_t/bin" "$_t/fake" "$_t/home/.private/bin"
export HOME="$_t/home"
cp "$_root/bin/wd" "$_root/bin/wd-sel" "$_t/bin/"
printf '#!/bin/sh\n# wd-help: echo\necho "args $*"; cat\n' \
  > "$_t/bin/wd-echo"
chmod +x "$_t/bin/wd-echo"
cat > "$_t/fake/wt" <<'FAKE'
#!/bin/sh
case "$1 $2" in
  "ls --refs") printf 'r:alpha\nr:beta\n' ;;
  ref*) case "$2" in
      r:alpha|r:beta|r:gamma) printf 'idle\t%s\trepo\tb\ta\t1m\tRA\t-\t-\t-\t/p/%s\n' \
        "${2#r:}" "${2#r:}" ;;
      *) echo "wt ref: $2: not a ref" >&2; exit 1 ;;
    esac ;;
esac
FAKE
chmod +x "$_t/fake/wt"
export PATH="$_t/fake:$PATH"
_s="$_t/bin/wd"

_pass=0 _fail=0
_check() {
  if eval "$2"; then _pass=$((_pass + 1)); echo "ok   $1"
  else _fail=$((_fail + 1)); echo "FAIL $1"; fi
}
_in='r:alpha
r:beta
bad
r:gamma'

_check "no subcommand: prints the picked refs, an unknown one left out" \
  'test "$(echo "$_in" | FZF_DEFAULT_OPTS=--filter=a "$_s" sel 2>/dev/null)" = "r:alpha
r:beta
r:gamma"'
_check "a subcommand gets its args and the picks on stdin" \
  'test "$(echo "$_in" | FZF_DEFAULT_OPTS=--filter=gam "$_s" sel echo x 2>/dev/null)" = "args x
r:gamma"'
_check "by its alias" \
  'test "$(echo "$_in" | FZF_DEFAULT_OPTS=--filter=bet "$_s" pick 2>/dev/null)" = "r:beta"'
echo "$_in" | FZF_DEFAULT_OPTS=--filter=zzz "$_s" sel echo > "$_t/out" 2>/dev/null
_check "nothing picked: exit 130, the subcommand never runs" \
  'test $? -eq 130 && ! test -s "$_t/out"'
_check "none piped: every unit from wt ls --refs" \
  'test "$(FZF_DEFAULT_OPTS=--filter=a "$_s" sel < /dev/null)" = "r:alpha
r:beta"'

echo "$_pass passed, $_fail failed"
test "$_fail" -eq 0
