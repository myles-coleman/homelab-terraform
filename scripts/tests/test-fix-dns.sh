#!/usr/bin/env bash
#
# Tests for scripts/fix-dns.sh.
#
# The three copied blocks derived the probe list from AWS_REGION and an optional
# SIGNOZ_ENDPOINT, and that derivation is the part that goes stale when a unit
# adds an endpoint. --dry-run prints the resolved list without touching the
# system, so all of it can be asserted here.
#
# Usage: scripts/tests/test-fix-dns.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
SCRIPT="$ROOT/scripts/fix-dns.sh"

TOTAL=7
n=0
fail() { printf 'FAIL %s/%s - %s\n' "$1" "$TOTAL" "$2" >&2; exit 1; }
pass() { printf 'PASS %s/%s - %s\n' "$1" "$TOTAL" "$2"; }

n=$((n + 1))
OUT="$(AWS_REGION=us-west-1 "$SCRIPT" --dry-run)"
printf '%s' "$OUT" | grep -q '^nameserver 8.8.8.8$' || fail "$n" "the resolver is written"
pass "$n" "the resolver is written"

n=$((n + 1))
printf '%s' "$OUT" | grep -q '^nameserver 8.8.4.4$' || fail "$n" "both servers are written"
pass "$n" "both servers are written"

n=$((n + 1))
printf '%s' "$OUT" | grep -q '^sts\.us-west-1\.amazonaws\.com$' \
  || fail "$n" "the STS host comes from AWS_REGION"
pass "$n" "the STS host comes from AWS_REGION"

n=$((n + 1))
if printf '%s' "$OUT" | grep -q 'signoz'; then
  fail "$n" "no signoz probe without SIGNOZ_ENDPOINT"
fi
pass "$n" "no signoz probe without SIGNOZ_ENDPOINT"

n=$((n + 1))
OUT="$(AWS_REGION=us-west-1 SIGNOZ_ENDPOINT=https://signoz.cowlab.org "$SCRIPT" --dry-run)"
printf '%s' "$OUT" | grep -q '^signoz\.cowlab\.org$' \
  || fail "$n" "the signoz host is probed with the scheme stripped"
pass "$n" "the signoz host is probed with the scheme stripped"

n=$((n + 1))
OUT="$(AWS_REGION=eu-west-2 "$SCRIPT" --dry-run)"
printf '%s' "$OUT" | grep -q '^sts\.eu-west-2\.amazonaws\.com$' \
  || fail "$n" "a different region changes the probe"
pass "$n" "a different region changes the probe"

n=$((n + 1))
rc=0
env -u AWS_REGION "$SCRIPT" --dry-run >/dev/null 2>&1 || rc=$?
[ "$rc" -eq 2 ] || fail "$n" "a missing AWS_REGION is a usage error (got $rc)"
pass "$n" "a missing AWS_REGION is a usage error"

printf '\nall %s assertions passed\n' "$TOTAL"
