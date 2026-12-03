#!/bin/sh
#
# tests/wt-cold-prs.sh [BIN] — scenarios for bin/wt-cold's prs()
# (RAS-144): an open PR the all-state page missed (older than its
# window) still maps its branch, open wins over a newer closed PR on
# the same branch, and open detail reaches the mapped PR. gh is a fake
# first on PATH answering by --state. BIN defaults to this checkout's
# bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/wtcp.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
export FAKE="$_t/fake" BIN="$_bin"
mkdir -p "$FAKE"
cat > "$FAKE/all" <<'EOF'
[{"number":9,"headRefName":"new","state":"MERGED","isDraft":false,
  "createdAt":"2026-12-01T00:00:00Z"},
 {"number":8,"headRefName":"reopened","state":"CLOSED","isDraft":false,
  "createdAt":"2026-11-01T00:00:00Z"}]
EOF
cat > "$FAKE/open" <<'EOF'
[{"number":1,"headRefName":"old","isDraft":true,"mergeStateStatus":"CLEAN",
  "statusCheckRollup":[],"headRefOid":"a1","updatedAt":"2026-12-02T00:00:00Z",
  "createdAt":"2025-01-01T00:00:00Z"},
 {"number":2,"headRefName":"reopened","isDraft":true,
  "mergeStateStatus":"CLEAN","statusCheckRollup":[],"headRefOid":"b2",
  "updatedAt":"2026-12-02T00:00:00Z","createdAt":"2025-02-01T00:00:00Z"}]
EOF
cat > "$FAKE/gh" <<'EOF'
#!/bin/sh
case "$*" in
  *"--state all"*) cat "$FAKE/all" ;;
  *"--state open"*) cat "$FAKE/open" ;;
esac
EOF
chmod +x "$FAKE/gh"
export PATH="$FAKE:$_bin:$PATH"

exec python3 - <<'EOF'
import importlib.machinery, importlib.util, os, sys
path = os.path.join(os.environ['BIN'], 'wt-cold')
loader = importlib.machinery.SourceFileLoader('wt_cold', path)
spec = importlib.util.spec_from_loader('wt_cold', loader)
w = importlib.util.module_from_spec(spec)
loader.exec_module(w)
fail = 0


def check(name, ok):
    global fail
    print(('ok   ' if ok else 'FAIL ') + name)
    fail |= not ok


best, opn = w.prs(os.environ['FAKE'])
old = best.get('old') or {}
check('open PR missed by the all-state page maps its branch',
      old.get('number') == 1 and old.get('state') == 'OPEN')
check('open detail reaches it', old.get('headRefOid') == 'a1')
check('open beats a newer closed PR on the same branch',
      best['reopened']['number'] == 2)
check('all-state PRs still map', best['new']['number'] == 9)
check('open list returned whole', len(opn) == 2)
sys.exit(fail)
EOF
