#!/bin/sh
#
# tests/wd.sh — scenarios for bin/wd's dispatch: a temp dir holds a
# copy of wd and fake wd-* subcommands. Nothing real is touched.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/wd.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
mkdir -p "$_t/bin" "$_t/link" "$_t/home/.private/bin"
export HOME="$_t/home"
cp "$_root/bin/wd" "$_t/bin/wd"
ln -s "$_t/bin/wd" "$_t/link/wd"

_pass=0 _fail=0
_ok() { _pass=$((_pass + 1)); echo "ok   $1"; }
_no() { _fail=$((_fail + 1)); echo "FAIL $1"; }
_check() { if eval "$2"; then _ok "$1"; else _no "$1"; fi; }

_sub() {  # name alias help
  printf '#!/bin/sh\n# wd-alias: %s\n# wd-help: %s\necho "%s $*"; cat\n' \
    "$2" "$3" "$1" > "$_t/bin/wd-$1"
  chmod +x "$_t/bin/wd-$1"
}
_sub alpha 'al a1' 'does alpha'
_sub beta '' 'does beta'
printf 'not a sub\n' > "$_t/bin/wd-notes"

_check "no args lists each subcommand, its aliases and help" \
  '"$_t/bin/wd" | grep -q "alpha  *al a1  *does alpha" &&
   "$_t/bin/wd" | grep -q "beta  *does beta"'
_check "a non-executable file is not a subcommand" \
  '! "$_t/bin/wd" | grep -q notes'
_check "by name: args and stdin pass through" \
  'test "$(echo in | "$_t/bin/wd" beta x y)" = "beta x y
in"'
_check "by any alias" \
  'test "$(: | "$_t/bin/wd" a1 z)" = "alpha z"'
_check "found through a symlink to wd" \
  'test "$(: | "$_t/link/wd" al)" = "alpha "'
"$_t/bin/wd" nope 2> "$_t/err"
_check "an unknown one: exit 2 and a stderr line" \
  'test $? -eq 2 && grep -q "no subcommand .nope." "$_t/err"'
printf '#!/bin/sh\n# wd-help: secret\necho "priv $*"\n' \
  > "$HOME/.private/bin/wd-priv"
chmod +x "$HOME/.private/bin/wd-priv"
_check "a private one in ~/.private/bin is listed and runs" \
  '"$_t/bin/wd" | grep -q "priv  *secret" &&
   test "$(: | "$_t/bin/wd" priv q)" = "priv q"'
mkdir -p "$_t/pathdir"
printf '#!/bin/sh\necho planted\n' > "$_t/pathdir/wd-evil"
chmod +x "$_t/pathdir/wd-evil"
PATH="$_t/pathdir:$PATH" "$_t/bin/wd" evil 2> /dev/null < /dev/null
_check "a wd-* elsewhere on PATH is never run" 'test $? -eq 2'
_sub gamma 'al' 'does gamma'
"$_t/bin/wd" beta 2> "$_t/err" < /dev/null
_check "two scripts claiming one alias is an error" \
  'test $? -eq 2 && grep -q "al claimed by wd-alpha and wd-gamma" "$_t/err"'

echo "$_pass passed, $_fail failed"
test "$_fail" -eq 0
