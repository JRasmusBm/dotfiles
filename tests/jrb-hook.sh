#!/bin/sh
#
# tests/jrb-hook.sh [BIN] — scenarios for bin/jrb-hook's trust gate:
# an untrusted hook notifies once per digest and heads status views
# (`jrb-hook untrusted`) until it runs trusted. HOME, LOCAL_CONFIG and
# a repo are a temp dir; notify (logging) and confirm (yes) are fakes
# first on PATH.
# Nothing real is touched. BIN defaults to this checkout's bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d /tmp/jrbh.XXXX)" && pwd -P)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
export HOME="$_t/home" LOCAL_CONFIG="$_t/cfg" FAKE="$_t/fake"
mkdir -p "$HOME" "$LOCAL_CONFIG" "$FAKE"
printf '#!/bin/sh\necho "$NOTIFY_CLASS|$*" >> "$FAKE/notified"\n' \
  > "$FAKE/notify"
printf '#!/bin/sh\nexit 0\n' > "$FAKE/confirm"
chmod +x "$FAKE/notify" "$FAKE/confirm"
export PATH="$FAKE:$_bin:$PATH"
_fail=0
ok() { echo "ok   $1"; }
no() { echo "FAIL $1"; _fail=1; }
check() { if eval "$2"; then ok "$1"; else no "$1"; fi; }

_r="$_t/myrepo"
git init -q "$_r"
mkdir -p "$_r/.jrb"
_h="$_r/.jrb/wt-hook"
printf '#!/bin/sh\necho "ran $*"\n' > "$_h"
chmod +x "$_h"
notes() { grep -c . "$FAKE/notified" 2>/dev/null || echo 0; }

echo "== 1. untrusted: skipped, notified once, a banner"
_out="$(jrb-hook "$_r" sync 2>/dev/null)"; _rc=$?
check "exit 1, hook not run" 'test "$_rc" = 1 && test -z "$_out"'
check "notified as env, naming the repo and the fix" \
  'grep -q "^env|myrepo hook untrusted .*dev trust $_h" "$FAKE/notified"'
jrb-hook "$_r" sync 2>/dev/null
check "a second call: no second notify" 'test "$(notes)" = 1'
_b="$(jrb-hook untrusted)"
check "banner names repo, since and what is off" \
  'test "$_b" = "! myrepo hook untrusted since $(date +%H:%M): tells and verdicts off (dev trust)"'

echo "== 2. edited while untrusted: a new digest notifies again"
echo '# v2' >> "$_h"
jrb-hook "$_r" sync 2>/dev/null
check "notified again" 'test "$(notes)" = 2'
check "one banner line" 'test "$(jrb-hook untrusted | grep -c .)" = 1'

echo "== 3. trusted by an absolute-path digest: runs, the banner goes"
openssl sha256 "$_h" >> "$HOME/..dev.digests"
check "banner empty once trusted" 'test -z "$(jrb-hook untrusted)"'
_out="$(jrb-hook "$_r" sync a)"
check "hook ran" 'test "$_out" = "ran sync a"'
check "state row dropped" \
  '! grep -qF "$_h" "$LOCAL_CONFIG/jrb-hook.untrusted"'

echo "== 4. untrusted again later: notifies again"
echo '# v3' >> "$_h"
jrb-hook "$_r" sync 2>/dev/null
check "notified" 'test "$(notes)" = 3'
check "banner back" 'jrb-hook untrusted | grep -q "^! myrepo hook"'

echo "== 5. a banner since another day shows the date"
printf '%s\t%s\t%s\n' "$_h" x "$(( $(date +%s) - 172800 ))" \
  >> "$LOCAL_CONFIG/jrb-hook.untrusted"
check "MM-DD HH:MM" \
  'jrb-hook untrusted | grep -qE "since [0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:"'

echo "== 6. dev trust through a relative path: the hook is trusted"
echo '# v4' >> "$_h"
(cd "$_r" && dev trust .jrb/wt-hook >/dev/null)
_out="$(jrb-hook "$_r" sync b 2>/dev/null)"
check "hook ran" 'test "$_out" = "ran sync b"'
check "digest names the absolute path" \
  'grep -qxF "$(openssl sha256 "$_h")" "$HOME/..dev.digests"'

exit "$_fail"
