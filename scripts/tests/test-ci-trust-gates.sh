#!/usr/bin/env bash
# test-ci-trust-gates.sh — assert agent branches stay validation-only.
#
# Spec 35: credentialed plan jobs must not run for refs/heads/agent/*, and the
# plan-role OIDC trust must independently deny that subject.
#
# Usage: ./scripts/tests/test-ci-trust-gates.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORKFLOW="$ROOT/.github/workflows/deploy.yaml"
OIDC="$ROOT/bootstrap/oidc.tf"
PASS=0

pass() { PASS=$((PASS + 1)); printf 'PASS %s\n' "$*"; }
fail() { printf 'FAIL %s\n' "$*" >&2; exit 1; }

[ -f "$WORKFLOW" ] || fail "missing $WORKFLOW"
[ -f "$OIDC" ] || fail "missing $OIDC"

# Extract a job block and assert its if: line excludes agent branches.
job_body() {
  python3 - "$WORKFLOW" "$1" <<'PY'
import sys
lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
job = sys.argv[2]
out, inside = [], False
for line in lines:
    if line.startswith("  ") and not line.startswith("    ") and line.rstrip().endswith(":"):
        name = line.strip()[:-1]
        if inside:
            break
        if name == job:
            inside = True
            out.append(line)
            continue
    if inside:
        out.append(line)
print("\n".join(out))
PY
}

for job in plan plan-bootstrap; do
  body="$(job_body "$job")"
  [ -n "$body" ] || fail "job $job not found in deploy.yaml"
  printf '%s\n' "$body" | grep -q "startsWith(github.ref, 'refs/heads/agent/')" \
    || fail "job $job does not exclude refs/heads/agent/*"
  pass "job $job excludes refs/heads/agent/*"
done

grep -qE 'test[[:space:]]*=[[:space:]]*"StringNotLike"' "$OIDC" \
  || fail "plan-role OIDC trust has no StringNotLike condition"
grep -q 'ref:refs/heads/agent/\*' "$OIDC" \
  || fail "plan-role OIDC trust does not deny refs/heads/agent/*"
pass "plan-role OIDC trust denies refs/heads/agent/*"

printf 'OK: %d trust-gate checks passed\n' "$PASS"
