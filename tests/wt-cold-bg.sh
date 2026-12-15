#!/bin/sh
#
# tests/wt-cold-bg.sh [BIN] — scenarios for bin/wt-cold judging an
# idle chat's background work by claude-live, not the pane's text
# (RAS-269): `Waiting for 1 background agent` an old turn left on
# screen is not background work; a subagent running per its
# transcript or a Bash tool shell under the Claude process is,
# WAITING up to an hour, then `background work overdue`. tmux is a
# fake first on PATH, the Claude processes real `sleep`s under a temp
# CLAUDE_CONFIG_DIR; LOCAL_CONFIG is a temp dir. BIN defaults to this
# checkout's bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/wtcb.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
export LOCAL_CONFIG="$_t/cfg" CLAUDE_CONFIG_DIR="$_t/cc" FAKE="$_t/fake" \
  BIN="$_bin"
mkdir -p "$LOCAL_CONFIG" "$FAKE" "$CLAUDE_CONFIG_DIR/sessions" "$_t/wt"
git -C "$_t/wt" init -q
git -C "$_t/wt" -c user.name=t -c user.email=t@t commit -q --allow-empty -m 1
# The pane an old turn left: its agent long handed back.
cat > "$FAKE/tmux" <<'EOF'
#!/bin/sh
test "$1" = capture-pane || exit 0
printf '⏺ Waiting for 1 background agent\n\n> \n  ← 1 agent\n'
EOF
printf '#!/bin/sh\n' > "$FAKE/gh"
chmod +x "$FAKE"/*
export PATH="$FAKE:$_bin:$PATH"

exec python3 - <<'EOF'
import importlib.machinery, importlib.util, json, os, re, subprocess
import sys, time
path = os.path.join(os.environ['BIN'], 'wt-cold')
loader = importlib.machinery.SourceFileLoader('wt_cold', path)
spec = importlib.util.spec_from_loader('wt_cold', loader)
w = importlib.util.module_from_spec(spec)
loader.exec_module(w)
F, T = os.environ['FAKE'], os.path.dirname(os.environ['FAKE'])
CC = os.environ['CLAUDE_CONFIG_DIR']
WT = T + '/wt'
# Weekends would not count toward the hour.
w.wk = lambda a, b=None: max(0, (w.NOW if b is None else b) - a)
fail = 0
procs = []


def check(name, ok):
    global fail
    print(('ok   ' if ok else 'FAIL ') + name)
    fail |= not ok


class B:
    repo, root = 'r', WT
    blocked, snoozed, waiting, focus, inbox = {}, {}, {}, {}, []
    prs = {}
    claude = [('%1', 's', WT)]


def chat(cmd, sub=None):
    """A Claude (cmd) in pane %1 at WT; sub: its subagent's lines."""
    for p in procs:
        p.kill()
    p = subprocess.Popen(cmd)
    procs.append(p)
    time.sleep(0.3)
    for f in os.listdir(CC + '/sessions'):
        os.remove(os.path.join(CC, 'sessions', f))
    json.dump(dict(pid=p.pid, sessionId='sid', cwd=WT, tmux='s:@1.%1'),
              open(f'{CC}/sessions/{p.pid}.json', 'w'))
    d = os.path.join(CC, 'projects', re.sub(r'[^A-Za-z0-9]', '-', WT))
    subprocess.run(['rm', '-rf', d])
    os.makedirs(d + '/sid/subagents')
    open(d + '/sid.jsonl', 'w').write('{}\n')
    if sub:
        open(d + '/sid/subagents/agent-a1.jsonl', 'w').write(
            '\n'.join(json.dumps(x) for x in sub) + '\n')
    w.procs.cache_clear()
    w.chats.cache_clear()
    w.NOW = time.time()


def judge(st):
    it = dict(slug='s', branch='b', sec='IN PROGRESS', path=WT)
    w.judge(B(), it, st)
    return it['state'], it['why']


now = time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())
reading = [dict(type='assistant', timestamp=now, message=dict(content=[
    dict(type='tool_use', id='t1', name='Read', input={})]))]
handed = reading + [dict(type='user', timestamp=now, message=dict(content=[
    dict(type='tool_result', tool_use_id='t1')])),
    dict(type='assistant', timestamp=now, message=dict(content=[
        dict(type='tool_use', id='t2', name='SubagentHandback', input={})]))]
shell = ['sh', '-c', 'sh -c "sleep 30; : shell-snapshots/x" & wait']

chat(['sleep', '30'], handed)
state, why = judge({})
check('stale screen text, agent handed back: not background work',
      'background' not in why and not why.startswith('on '))

chat(['sleep', '30'], reading)
check('subagent mid tool call: waiting on it',
      judge({}) == ('WAITING', 'on 1 subagent, working (0m)'))

chat(shell)
check('Bash tool shell under the Claude: waiting on it',
      judge({})[1].startswith('on 1 shell ('))
st = {'r/s': {'bg_at': w.NOW - 2 * 3600}}
check('shell past the hour: overdue',
      judge(st) == ('STALLED', 'background work overdue: investigate'))

chat(['sleep', '30'])
st = {'r/s': {'bg_at': w.NOW - 2 * 3600}}
state, why = judge(st)
check('nothing runs any more: no overdue, bg_at dropped',
      'overdue' not in why and 'bg_at' not in st['r/s'])

for p in procs:
    p.kill()
sys.exit(fail)
EOF
