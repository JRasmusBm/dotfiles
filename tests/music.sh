#!/bin/sh
#
# tests/music.sh — bin/music against a throwaway tmux server, a fake
# ncspot and a listening socket standing in for ncspot's IPC. The
# real ncspot and tmux server are not touched.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/tmusic.XXXX)"
unset TMUX TMUX_PANE
export TMUX_TMPDIR="$_t/s" NCSPOT_SOCK="$_t/ncspot.sock"
trap 'tmux kill-server 2>/dev/null; kill $_nc 2>/dev/null; rm -rf "$_t"' EXIT
_nc=''
mkdir -p "$TMUX_TMPDIR" "$_t/bin"
printf '#!/bin/sh\nexec -a ncspot sleep 600\n' > "$_t/bin/ncspot"
chmod +x "$_t/bin/ncspot"
export PATH="$_t/bin:$PATH"

_fail=0
_check() {
  if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; _fail=1; fi
}
_m() { "$_root/bin/music" "$@"; }

_check "a command without ncspot running exits 1" '! _m next'

nc -lU "$NCSPOT_SOCK" > "$_t/got" &
_nc=$!
sleep 0.3
_m playpause
sleep 0.3
_check "a command goes to the socket" 'grep -qx playpause "$_t/got"'

_m >/dev/null 2>&1
_check "no session: starts \`music\` running ncspot" \
  'tmux list-panes -s -t =music -F "#{pane_start_command}" | grep -q ncspot'

tmux kill-server
tmux new-session -d -s music
_m >/dev/null 2>&1
_check "session without ncspot: ncspot starts in a new window" \
  'test "$(tmux list-windows -t =music | wc -l)" -eq 2'

_m >/dev/null 2>&1
_check "ncspot running: no second one" \
  'test "$(tmux list-windows -t =music | wc -l)" -eq 2'

exit $_fail
