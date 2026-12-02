#!/bin/sh
#
# tests/wt-cold-next.sh [BIN] — scenarios for bin/wt-cold reading a
# repo's own next move (RAS-141): an open PR's why is `jrb-hook next`'s
# line when the hook prints one, else the generic ladder; a merged PR
# READY TO DEPLOY asks the hook too; a NEEDS FOCUS row's text gives way
# to the computed why once the worktree's head or the freeze differ from
# what `wt fx` wrote it under, or the PR's checks moved; a row without
# them (written before) shows the computed why. jrb-hook and gh are
# fakes first on PATH, the freeze a temp $FREEZE_FILE; LOCAL_CONFIG is
# a temp dir. BIN defaults to this checkout's bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/wtcn.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
export LOCAL_CONFIG="$_t/cfg" FAKE="$_t/fake" BIN="$_bin" \
  FREEZE_FILE="$_t/freeze"
mkdir -p "$LOCAL_CONFIG" "$FAKE" "$_t/wt"
git -C "$_t/wt" init -q
git -C "$_t/wt" -c user.name=t -c user.email=t@t commit -q --allow-empty -m 1
cat > "$FAKE/jrb-hook" <<'EOF'
#!/bin/sh
echo "$*" >> "$FAKE/hook"
test -s "$FAKE/line" || exit 1
cat "$FAKE/line"
EOF
printf '#!/bin/sh\n' > "$FAKE/gh"
chmod +x "$FAKE"/*
export PATH="$FAKE:$_bin:$PATH"

exec python3 - <<'EOF'
import importlib.machinery, importlib.util, os, subprocess, sys
path = os.path.join(os.environ['BIN'], 'wt-cold')
loader = importlib.machinery.SourceFileLoader('wt_cold', path)
spec = importlib.util.spec_from_loader('wt_cold', loader)
w = importlib.util.module_from_spec(spec)
loader.exec_module(w)
F, T = os.environ['FAKE'], os.path.dirname(os.environ['FAKE'])
fail = 0


def check(name, ok):
    global fail
    print(('ok   ' if ok else 'FAIL ') + name)
    fail |= not ok


def say(line):
    open(os.path.join(F, 'line'), 'w').write(line)


class B:
    repo, root = 'r', T + '/wt'
    blocked, snoozed, waiting, claude, inbox = {}, {}, {}, [], []

    def __init__(self, pr, focus=None):
        self.prs = None if pr is None else {'b': pr}
        self.focus = {'s': ['s', 'b'] + focus} if focus else {}


def why(sec, pr, focus=None, st=None):
    w.frozen.cache_clear()
    it = dict(slug='s', branch='b', sec=sec, path=T + '/wt')
    w.judge(B(pr, focus), it, st if st is not None else {})
    return it['why']


def opn(**kw):
    pr = dict(number=7, state='OPEN', isDraft=False,
              mergeStateStatus='CLEAN', headRefOid='abc', updatedAt='T1',
              statusCheckRollup=[dict(startedAt='C0', completedAt='C1')])
    pr.update(kw)
    return pr


def head():
    return subprocess.run(['git', '-C', T + '/wt', 'rev-parse', 'HEAD'],
                          capture_output=True, text=True).stdout.strip()


def freeze(on):
    f = os.environ['FREEZE_FILE']
    if on:
        open(f, 'w').write('end: 2999-01-01T00:00:00+01:00\n')
    elif os.path.exists(f):
        os.remove(f)


say('abc ready: merge it')
check('open PR: the hook line', why('IN PROGRESS', opn())
      == '#7 abc ready: merge it')
hook = open(os.path.join(F, 'hook')).read().split()
check('hook gets slug, pr, state, head, updatedAt, checks time',
      hook[1:] == ['next', 's', '7', 'OPEN', 'abc', 'T1', 'C1'])

say('')
check('no hook line: the ladder', why('IN PROGRESS', opn())
      == '#7 clean+green: ship?')

merged = dict(number=7, state='MERGED')
w.RETIRE = False
say('merged = live: verify it')
check('merged READY TO DEPLOY: the hook line',
      why('READY TO DEPLOY', merged) == 'merged = live: verify it')
say('')
check('merged READY TO DEPLOY, no hook: ship it',
      why('READY TO DEPLOY', merged) == 'merged: ship it')
w.RETIRE = True

say('abc ready: merge it')
freeze(True)
st = {}
row = ['freeze? ship', head(), 'frozen']
check('focus row as written', why('NEEDS FOCUS', opn(), row, st)
      == 'needs focus: freeze? ship')
check('bot comment (updatedAt only): text kept',
      why('NEEDS FOCUS', opn(updatedAt='T2'), row, st)
      == 'needs focus: freeze? ship')
check('failed gh tick: text kept', why('NEEDS FOCUS', None, row, st)
      == 'needs focus: freeze? ship')
check('after a failed gh tick: text kept', why('NEEDS FOCUS', opn(), row,
      st) == 'needs focus: freeze? ship')
freeze(False)
check('freeze ended: computed why', why('NEEDS FOCUS', opn(), row, st)
      == 'needs focus: #7 abc ready: merge it')

check('row written before rollout (EXP-1313): computed why',
      why('NEEDS FOCUS', opn(), ['freeze? ship'], {})
      == 'needs focus: #7 abc ready: merge it')

st = {}
row = ['look at it', head(), 'open']
why('NEEDS FOCUS', opn(), row, st)
done = opn(statusCheckRollup=[dict(startedAt='C0', completedAt='C2')])
check('check finished: computed why', why('NEEDS FOCUS', done, row, st)
      == 'needs focus: #7 abc ready: merge it')
subprocess.run(['git', '-C', T + '/wt', '-c', 'user.name=t', '-c',
                'user.email=t@t', 'commit', '-q', '--allow-empty', '-m', '2'])
check('new commit: computed why', why('NEEDS FOCUS', done, row, st)
      == 'needs focus: #7 abc ready: merge it')
check('rewritten row: its text again', why('NEEDS FOCUS', done,
      ['look again', head(), 'open'], st) == 'needs focus: look again')
sys.exit(fail)
EOF
