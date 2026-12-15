#!/bin/sh
#
# tests/flow.sh [BIN] — flow lists nodes from every layer, prints a
# node merged across layers (public first, then $LOCAL_CONFIG/
# flow-locations in order), and stays silent with no extra layers.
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
echo 'PUBLIC SHIP' > "$_t/pub/shipping.md"
echo 'PUBLIC WAIT' > "$_t/pub/waiting.md"
echo 'A SHIP' > "$_t/a/shipping.md"
echo 'B SHIP' > "$_t/b/shipping.md"
echo 'A ONLY' > "$_t/a/extra.md"
printf '# layers\n%s\n\n%s\n%s\n' "$_t/a" "$_t/missing" "$_t/b" \
  > "$_t/conf/flow-locations"

export FLOW_NODES="$_t/pub" LOCAL_CONFIG="$_t/conf"

out="$("$_bin/flow")"
has  "list counts extra layers" "$out" "shipping  + 2"
has  "list shows a public-only node" "$out" "waiting"
lacks "public-only node unmarked" "$out" "waiting  +"
has  "list shows an extra-only node" "$out" "extra  + 1 (no public node)"

out="$("$_bin/flow" shipping)"
has  "node starts with public" "$(printf '%s\n' "$out" | head -1)" \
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

export LOCAL_CONFIG="$_t/none"
out="$("$_bin/flow" shipping 2>&1)"
[ "$out" = "PUBLIC SHIP" ] && ok "silent without flow-locations" \
  || no "silent without flow-locations" "$out"

exit "$_fail"
