#!/bin/sh
#
# tests/v.sh [BIN] — v restores an idle nvim session only when
# nothing is opened: a file or a quickfix list (-q) skips it.
# BIN defaults to this checkout's bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/tv.XXXX)"
trap 'rm -rf "$_t"' EXIT

_fail=0
ok() { echo "ok   $1"; }
no() { echo "FAIL $1: $2"; _fail=1; }

mkdir -p "$_t/bin" "$_t/repo"
printf '#!/bin/sh\necho "$*"\n' > "$_t/bin/nvim"
printf '#!/bin/sh\necho %s\n' "$_t/sock" > "$_t/bin/nvim-server-name"
chmod +x "$_t/bin/"*
git -C "$_t/repo" init -q
echo 'set x' > "$_t/repo/.git/nvim-idle-session.vim"

run() { (cd "$_t/repo" && PATH="$_t/bin:$PATH" "$_bin/v" "$@"); }

case "$(run)" in *-S*) ok "no args restores" ;;
  *) no "no args restores" "$(run)" ;; esac
case "$(run -q qf)" in *-S*) no "-q skips restore" "$(run -q qf)" ;;
  *) ok "-q skips restore" ;; esac
case "$(run a.md)" in *-S*) no "file skips restore" "$(run a.md)" ;;
  *) ok "file skips restore" ;; esac

exit "$_fail"
