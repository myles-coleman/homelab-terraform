#!/usr/bin/env bash
#
# Tests for scripts/plan-has-changes.sh.
#
# The plan jobs comment only when a plan changes something. A false "changed"
# rewrites the comment on every push; a false "not changed" hides a plan. Both
# directions are pinned, plus the unreadable-plan case.
#
# Usage: scripts/tests/test-plan-has-changes.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
SCRIPT="$ROOT/scripts/plan-has-changes.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

TOTAL=10
n=0
fail() { printf 'FAIL %s/%s - %s\n' "$1" "$TOTAL" "$2" >&2; exit 1; }
pass() { printf 'PASS %s/%s - %s\n' "$1" "$TOTAL" "$2"; }

# case NAME WANT_JSON BODY
case_rc() {
  n=$((n + 1))
  local name="$1" want="$2" body="$3" rc=0
  printf '%s\n' "$body" > "${TMP}/plan.json"
  "$SCRIPT" "${TMP}/plan.json" >/dev/null 2>&1 || rc=$?
  [ "$rc" -eq "$want" ] || fail "$n" "$name (exit $rc, want $want)"
  pass "$n" "$name"
}

case_rc "a no-op plan is not a change" 1 '{"resource_changes":[{"change":{"actions":["no-op"]}}]}'
case_rc "a create is a change" 0 '{"resource_changes":[{"change":{"actions":["create"]}}]}'
case_rc "an update is a change" 0 '{"resource_changes":[{"change":{"actions":["update"]}}]}'
case_rc "a replace is a change" 0 '{"resource_changes":[{"change":{"actions":["delete","create"]}}]}'
case_rc "a delete is a change" 0 '{"resource_changes":[{"change":{"actions":["delete"]}}]}'
case_rc "mixed no-op and update is a change" 0 '{"resource_changes":[{"change":{"actions":["no-op"]}},{"change":{"actions":["update"]}}]}'
case_rc "an empty resource_changes is not a change" 1 '{"resource_changes":[]}'
case_rc "a plan without resource_changes is not a change" 1 '{}'

n=$((n + 1))
printf 'not json\n' > "${TMP}/bad.json"
rc=0
"$SCRIPT" "${TMP}/bad.json" >/dev/null 2>&1 || rc=$?
[ "$rc" -eq 2 ] || fail "$n" "malformed JSON exits 2 (got $rc)"
pass "$n" "malformed JSON exits 2"

n=$((n + 1))
rc=0
"$SCRIPT" "${TMP}/nope.json" >/dev/null 2>&1 || rc=$?
[ "$rc" -eq 2 ] || fail "$n" "a missing plan exits 2 (got $rc)"
pass "$n" "a missing plan exits 2"

printf '\nall %s assertions passed\n' "$TOTAL"
