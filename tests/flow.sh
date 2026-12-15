#!/bin/sh
#
# tests/flow.sh [BIN] — flow lists nodes from both layers, prints a
# node followed by its private half, and stays silent without a
# private layer. BIN defaults to this checkout's bin/.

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

mkdir -p "$_t/pub" "$_t/priv"
echo 'PUBLIC SHIP' > "$_t/pub/shipping.md"
echo 'PUBLIC WAIT' > "$_t/pub/waiting.md"
echo 'PRIVATE SHIP' > "$_t/priv/shipping.md"
echo 'PRIVATE ONLY' > "$_t/priv/extra.md"

export FLOW_NODES="$_t/pub" FLOW_PRIVATE_NODES="$_t/priv"

out="$("$_bin/flow")"
has  "list marks a private half" "$out" "shipping  + private"
has  "list shows a public-only node" "$out" "waiting"
lacks "public-only node unmarked" "$out" "waiting  +"
has  "list shows a private-only node" "$out" "extra  private only"

out="$("$_bin/flow" shipping)"
has  "node prints public" "$out" "PUBLIC SHIP"
has  "node prints private half" "$out" "## Private half"
has  "private after public" "$(printf '%s\n' "$out" | tail -1)" \
  "PRIVATE SHIP"

out="$("$_bin/flow" shipping.md)"
has  ".md suffix accepted" "$out" "PRIVATE SHIP"

out="$("$_bin/flow" waiting)"
lacks "no header without private half" "$out" "Private half"

"$_bin/flow" nope 2>/dev/null && no "unknown node fails" "exit 0" \
  || ok "unknown node fails"

export FLOW_PRIVATE_NODES="$_t/missing"
out="$("$_bin/flow" shipping 2>&1)"
[ "$out" = "PUBLIC SHIP" ] && ok "silent without private layer" \
  || no "silent without private layer" "$out"

exit "$_fail"
