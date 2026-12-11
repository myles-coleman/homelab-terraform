#!/usr/bin/env bash
#
# Tests for scripts/units-matrix.sh.
#
# The matrix feeds both validate and plan, so a unit it misses is a unit CI never
# checks. `plan_role` must match the role bootstrap/oidc.tf created, which is the
# unit path with `/` flattened, so the flattening is pinned here.
#
# Usage: scripts/tests/test-units-matrix.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
SCRIPT="$ROOT/scripts/units-matrix.sh"

TOTAL=8
n=0
fail() { printf 'FAIL %s/%s - %s\n' "$1" "$TOTAL" "$2" >&2; exit 1; }
pass() { printf 'PASS %s/%s - %s\n' "$1" "$TOTAL" "$2"; }

run() { RC=0; OUT="$(printf '%s' "$1" | "$SCRIPT" 2>&1)" || RC=$?; }

n=$((n + 1))
run "modules/cloudflare/terragrunt.hcl
modules/signoz-dashboards/terragrunt.hcl
"
want='{"include":[{"module":"cloudflare","plan_role":"cloudflare"},{"module":"signoz-dashboards","plan_role":"signoz-dashboards"}]}'
[ "$RC" -eq 0 ] && [ "$OUT" = "$want" ] || fail "$n" "two units become two rows (got $OUT)"
pass "$n" "two units become two rows"

n=$((n + 1))
run "modules/zeta/terragrunt.hcl
modules/alpha/terragrunt.hcl
"
want='{"include":[{"module":"alpha","plan_role":"alpha"},{"module":"zeta","plan_role":"zeta"}]}'
[ "$OUT" = "$want" ] || fail "$n" "units are sorted (got $OUT)"
pass "$n" "units are sorted"

n=$((n + 1))
run "modules/argocd/install/terragrunt.hcl
"
want='{"include":[{"module":"argocd/install","plan_role":"argocd-install"}]}'
[ "$OUT" = "$want" ] || fail "$n" "a nested path flattens into the role (got $OUT)"
pass "$n" "a nested path flattens into the role"

n=$((n + 1))
run "modules/cloudflare/terragrunt.hcl
modules/cloudflare/main.tf
"
want='{"include":[{"module":"cloudflare","plan_role":"cloudflare"}]}'
[ "$OUT" = "$want" ] || fail "$n" "a non-unit file is not a unit (got $OUT)"
pass "$n" "a non-unit file is not a unit"

n=$((n + 1))
run ""
if [ "$RC" -eq 1 ] && printf '%s' "$OUT" | grep -q 'no units found'; then
  pass "$n" "an empty list fails instead of an empty matrix"
else
  fail "$n" "an empty list fails instead of an empty matrix (exit $RC: $OUT)"
fi

n=$((n + 1))
run "modules/only/terragrunt.hcl"
[ "$(printf '%s' "$OUT" | jq '.include | length')" = "1" ] || fail "$n" "the output is valid JSON"
pass "$n" "the output is valid JSON"

n=$((n + 1))
if "$SCRIPT" --help | grep -q 'plan_role'; then
  pass "$n" "--help explains plan_role"
else
  fail "$n" "--help explains plan_role"
fi

n=$((n + 1))
rc=0
"$SCRIPT" extra >/dev/null 2>&1 || rc=$?
[ "$rc" -eq 2 ] || fail "$n" "an unexpected argument exits 2 (got $rc)"
pass "$n" "an unexpected argument exits 2"

printf '\nall %s assertions passed\n' "$TOTAL"
