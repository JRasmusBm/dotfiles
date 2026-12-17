#!/bin/sh
#
# tests/flow.sh [BIN] — flow lists nodes from every layer, prints a
# node merged across layers (public first, then $LOCAL_CONFIG/
# flow-locations in order), stays silent with no extra layers, and
# -e opens the node's file, several layers' as a quickfix list.
# BIN defaults to this checkout's bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/tflow.XXXX)"
trap 'rm -rf "$_t"' EXIT

_fail=0
ok() { echo "ok   $1"; }
no() { echo "FAIL $1: $2"; _fail=1; }
has() { printf '%s\n' "$2" | grep -qF -- "$3" && ok "$1" || no "$1" "$2"; }
lacks() { printf '%s\n' "$2" | grep -qF -- "$3" && no "$1" "$2" || ok "$1"; }

mkdir -p "$_t/pub" "$_t/a" "$_t/b" "$_t/conf"
printf '# When shipping\nPUBLIC SHIP\n' > "$_t/pub/shipping.md"
echo 'PUBLIC WAIT' > "$_t/pub/waiting.md"
echo 'A SHIP' > "$_t/a/shipping.md"
echo 'B SHIP' > "$_t/b/shipping.md"
printf '# When extra\nA ONLY\n' > "$_t/a/extra.md"
printf '# layers\n%s\n\n%s\n%s\n' "$_t/a" "$_t/missing" "$_t/b" \
  > "$_t/conf/flow-locations"

export FLOW_NODES="$_t/pub" LOCAL_CONFIG="$_t/conf"

out="$("$_bin/flow")"
has  "list counts extra layers" "$out" "shipping  + 2"
has  "list shows a public-only node" "$out" "waiting"
lacks "public-only node unmarked" "$out" "waiting  +"
has  "list shows an extra-only node" "$out" "extra  + 1 (no public node)"
has  "title is the when column" "$out" \
  "shipping  + 2                When shipping"
has  "extra-only node: its layer's title" "$out" "(no public node)  When extra"
printf '%s\n' "$out" | grep -qx waiting && ok "no title: name alone" \
  || no "no title: name alone" "$out"

out="$("$_bin/flow" shipping)"
has  "node starts with public" "$(printf '%s\n' "$out" | sed -n 2p)" \
  "PUBLIC SHIP"
has  "layer header" "$out" "## Layer: $_t/a"
_order="$(printf '%s\n' "$out" | grep SHIP | tr '\n' ' ')"
[ "$_order" = "PUBLIC SHIP A SHIP B SHIP " ] && ok "layers in order" \
  || no "layers in order" "$_order"

out="$("$_bin/flow" shipping.md)"
has  ".md suffix accepted" "$out" "B SHIP"

out="$("$_bin/flow" waiting)"
lacks "no header without extra layers" "$out" "Layer"

out="$("$_bin/flow" extra)"
has  "extra-only node prints" "$out" "A ONLY"

"$_bin/flow" nope 2>/dev/null && no "unknown node fails" "exit 0" \
  || ok "unknown node fails"

printf '#!/bin/sh\necho "$@" > %s\n[ "$1" = -q ] && cat "$2" > %s\n:\n' \
  "$_t/args" "$_t/qf" \
  > "$_t/ed" && chmod +x "$_t/ed"
EDITOR="$_t/ed" "$_bin/flow" -e shipping
_want="$_t/pub/shipping.md:1:$_t/pub
$_t/a/shipping.md:1:$_t/a
$_t/b/shipping.md:1:$_t/b"
[ "$(cat "$_t/qf")" = "$_want" ] && ok "-e: every layer in quickfix" \
  || no "-e: every layer in quickfix" "$(cat "$_t/qf")"

EDITOR="$_t/ed" "$_bin/flow" -e waiting
[ "$(cat "$_t/args")" = "$_t/pub/waiting.md" ] \
  && ok "-e: one layer opens its file" || no "-e: one layer" "$(cat "$_t/args")"

EDITOR="$_t/ed" "$_bin/flow" -e brand-new
[ "$(cat "$_t/args")" = "$_t/pub/brand-new.md" ] \
  && ok "-e: a new node opens in public" || no "-e: new" "$(cat "$_t/args")"

export LOCAL_CONFIG="$_t/none"
out="$("$_bin/flow" shipping 2>&1)"
[ "$out" = "$(printf '# When shipping\nPUBLIC SHIP')" ] \
  && ok "silent without flow-locations" \
  || no "silent without flow-locations" "$out"

exit "$_fail"
