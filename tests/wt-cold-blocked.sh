#!/bin/sh
#
# tests/wt-cold-blocked.sh [BIN] — scenarios for bin/wt-cold judging a
# row `wt rb #N` blocked on a PR: a PR whose branch is a board row is
# that row (its state, like a worktree blocker); a PR on no row is
# asked of gh: open keeps it WAITING, merged or closed is gone, an
# unreadable one says so. Never "gone" without the PR's state. gh is a
# fake first on PATH answering `pr view N` from $FAKE/state-N;
# LOCAL_CONFIG is a temp dir. BIN defaults to this checkout's bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/wtcb.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
export LOCAL_CONFIG="$_t/cfg" FAKE="$_t/fake" BIN="$_bin"
mkdir -p "$LOCAL_CONFIG" "$FAKE"
: > "$FAKE/gh.log"
cat > "$FAKE/gh" <<'EOF'
#!/bin/sh
echo "$*" >> "$FAKE/gh.log"
test "$1 $2" = "pr view" || exit 0
cat "$FAKE/state-$3" 2>/dev/null || exit 1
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
F = os.environ['FAKE']
fail = 0


def check(name, ok):
    global fail
    print(('ok   ' if ok else 'FAIL ') + name)
    fail |= not ok


def pr_state(n, state):
    open(os.path.join(F, f'state-{n}'), 'w').write(state + '\n')


def board(blocker):
    b = w.Board.__new__(w.Board)
    b.repo, b.root = 'r', F
    b.snoozed, b.focus, b.claude, b.inbox = {}, {}, [], []
    b.prs = {'fix/owner': dict(number=12426, state='OPEN', isDraft=False)}
    b.open = []
    b.waiting = {'owner': ['owner', 'fix/owner', '2999-01-01T00:00',
                           'PR 12426 merges']}
    b.blocked = {'child': ['child', 'fix/child', blocker]}
    b.items, b.slug_of = {}, {}
    for sec, br, slug in (('IN PROGRESS', 'fix/owner', 'owner'),
                          ('BLOCKED', 'fix/child', 'child')):
        b.slug_of[br] = slug
        b.items[slug] = dict(repo='r', root=F, sec=sec, branch=br,
                             slug=slug, path=F)
    return b


def judged(blocker):
    b = board(blocker)
    w.judge(b, b.items['child'], {})
    return b.items['child']


it = judged('#12426')
check('PR owned by a board row: that row, not gone',
      it['state'] == 'WAITING' and 'owner' in it['why']
      and 'gone' not in it['why'])
it = judged('https://github.com/o/r/pull/12426')
check('PR URL owned by a board row: that row',
      it['state'] == 'WAITING' and 'owner' in it['why'])

pr_state(12438, 'OPEN')
it = judged('#12438')
check('open PR on no row: WAITING on it',
      it['state'] == 'WAITING' and '#12438' in it['why'])
check('asked gh for its state',
      'pr view 12438' in open(os.path.join(F, 'gh.log')).read())

pr_state(12439, 'MERGED')
it = judged('#12439')
check('merged PR on no row: gone',
      it['state'] == 'STALLED' and 'merged' in it['why']
      and 'wt ip' in it['why'])

pr_state(12440, 'CLOSED')
it = judged('#12440')
check('closed PR on no row: gone',
      it['state'] == 'STALLED' and 'closed' in it['why'])

it = judged('#12441')
check('unreadable PR: says so, not gone',
      it['state'] == 'STALLED' and "couldn't read #12441" in it['why'])

it = judged('vanished-slug')
check('worktree blocker no longer on the board: gone',
      it['state'] == 'STALLED' and 'is gone' in it['why'])
sys.exit(fail)
EOF
