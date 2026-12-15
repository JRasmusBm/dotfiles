#!/bin/sh
#
# tests/wt-eta.sh [BIN] — scenarios for bin/wt-eta: sync logs each step
# a shipping unit reaches (word from its merge wait, the rest from the
# repo hook's ship-steps) once, and re-estimates live at each new step
# from the medians of past ships; no history, no estimate; a step past
# its median reads late; report shows actual vs median per step. A
# fake jrb-hook first on PATH answers from $FAKE/steps.<pr>. Nothing
# real is touched. BIN defaults to this checkout's bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/wte.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
export LOCAL_CONFIG="$_t/cfg" FAKE="$_t/fake"
_b="$LOCAL_CONFIG/worktrees"
mkdir -p "$_b" "$FAKE" "$_t/r"
_fail=0
ok() { echo "ok   $1"; }
no() { echo "FAIL $1"; _fail=1; }
check() { if eval "$2"; then ok "$1"; else no "$1"; fi; }

cat > "$FAKE/jrb-hook" <<'EOF'
#!/bin/sh
test "$2" = ship-steps && cat "$FAKE/steps.$3" 2>/dev/null
EOF
chmod +x "$FAKE/jrb-hook"
# wt deployed: logged, a live step moves the row on.
printf '#!/bin/sh\necho "$*" >> "$FAKE/wt.calls"\n' > "$FAKE/wt"
chmod +x "$FAKE/wt"
export PATH="$FAKE:$PATH"
_log="$_b/r.eta"
_now=$(date +%s)
# _wait <slug> <event> <start>
_wait() { printf '%s\tb\t\twhat\t%s\t%s\t%s\n' "$1" "$3" "$_t/r" "$2" \
  >> "$_b/r.waiting"; }
_sync() { "$_bin/wt-eta" sync "$_t/r"; }
_label() { python3 -c "
import importlib.util as u; from importlib.machinery import SourceFileLoader
ld = SourceFileLoader('e', '$_bin/wt-eta')
m = u.module_from_spec(u.spec_from_loader('e', ld)); ld.exec_module(m)
print(m.labels('r').get('$1', ''))"; }

# Two past ships: accepted +10m, merged +20m, deploying +30m, live +40m.
_t0=$((_now - 7200))
for _p in 1 2; do
  printf 'accepted\t%s\nmerged\t%s\ndeploying\t%s\nlive\t%s\n' \
    $((_t0 + 600)) $((_t0 + 1800)) $((_t0 + 3600)) $((_t0 + 6000)) \
    > "$FAKE/steps.$_p"
  _wait "old$_p" "merge:#$_p" "$_t0"
done
# old1 sits under # DEPLOYING, old2 already under # PROD REVIEW.
printf '# DEPLOYING\nf/old1\n# PROD REVIEW\nf/old2\n' > "$_b/r"
# _calls: wt's calls, once its detached runs land.
_calls() { for _i in 1 2 3 4 5 6 7 8 9 10; do
  test "$(wc -l < "$FAKE/wt.calls" 2>/dev/null || echo 0)" -ge "$1" \
    && break; sleep 0.2; done
  tr '\n' '|' < "$FAKE/wt.calls"; }
_sync
check 'past ships: each step logged once' \
  '[ "$(grep -c "	step	" "$_log")" = 10 ]'
check 'live under DEPLOYING runs wt deployed, not under PROD REVIEW' \
  '[ "$(_calls 1)" = "deployed old1|" ]'
: > "$_b/r.waiting"
_sync
check 'a second sync logs nothing new' \
  '[ "$(grep -c "	step	" "$_log")" = 10 ]'
check 'still DEPLOYING, its wait gone: the move is retried' \
  '[ "$(_calls 2)" = "deployed old1|deployed old1|" ]'
rm -f "$_b/r"
check 'a live ship reads live HH:MM' \
  '[ "$(_label old1)" = "live $(date -r $((_t0 + 6000)) +%H:%M)" ]'

# A new ship: the word 5 minutes ago, nothing else yet.
_w=$((_now - 300))
_wait new "merge:#3" "$_w"
_sync
_eta=$((_w + 600 + 1200 + 1800 + 2400))
check 'word: estimate is word + the medians left' \
  'grep -q "	new	3	est	word	$_eta\$" "$_log"'
check 'on time: no late mark' \
  '[ "$(_label new)" = "live ~$(date -r $_eta +%H:%M)" ]'

# Accepted 2 minutes ago.
printf 'accepted\t%s\n' $((_now - 120)) > "$FAKE/steps.3"
_sync
check 'new step: re-estimated' \
  '[ "$(grep -c "	new	3	est	" "$_log")" = 2 ]'
_eta=$((_now - 120 + 1200 + 1800 + 2400))
check 'new step: estimate is its time + the medians left' \
  '[ "$(_label new)" = "live ~$(date -r $_eta +%H:%M)" ]'

# The word 20 minutes ago, accepted's median 10m: 10m late.
_wait slow "merge:#4" $((_now - 1200))
_sync
_eta=$((_now - 1200 + 600 + 1200 + 1800 + 2400))
check 'past its median: late by the overrun' \
  '[ "$(_label slow)" = "live ~$(date -r $_eta +%H:%M), 10m late" ]'

"$_bin/wt-eta" report r --days 1 > "$FAKE/report"
check 'report: medians per step' \
  'grep -q "^# r: median accepted 10m  merged 20m" "$FAKE/report"'
check 'report: an in-flight ship says where it sits' \
  'grep -q "^#3 new: accepted .*at accepted 2m" "$FAKE/report"'
check 'report: where the time went' 'grep -q "^time went: " "$FAKE/report"'

rm -f "$_log" "$_b/r.waiting"
_wait solo "merge:#3" "$_w"
_sync
check 'no past ships: no estimate' '! grep -q "	est	" "$_log"'
check 'no estimate: no label' '[ -z "$(_label solo)" ]'

exit $_fail
