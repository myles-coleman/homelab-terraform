#!/usr/bin/env bash
#
# Tests for scripts/find-pr.sh, against a fake gh on PATH.
#
# Plan jobs run on a push and have no pull-request payload, so they look the PR
# up by branch. Having none is normal (a branch with no PR yet) and must not fail
# the plan; a real lookup must pass the branch name through unchanged.
#
# Usage: scripts/tests/test-find-pr.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
SCRIPT="$ROOT/scripts/find-pr.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

BIN="${TMP}/bin"
GH_LOG="${TMP}/gh.log"
mkdir -p "$BIN"
cat > "${BIN}/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${GH_LOG:?}"
[ -n "${GH_PR:-}" ] && printf '%s\n' "${GH_PR}"
exit 0
EOF
chmod +x "${BIN}/gh"

TOTAL=5
n=0
fail() { printf 'FAIL %s/%s - %s\n' "$1" "$TOTAL" "$2" >&2; exit 1; }
pass() { printf 'PASS %s/%s - %s\n' "$1" "$TOTAL" "$2"; }

invoke() { # branch pr
  RC=0
  : > "$GH_LOG"
  OUT="$(env -u GITHUB_REF_NAME \
    GITHUB_REF_NAME="$1" GH_PR="$2" GH_LOG="$GH_LOG" PATH="${BIN}:${PATH}" \
    "$SCRIPT" 2>&1)" || RC=$?
}

invoke "my-branch" 42
n=$((n + 1))
[ "$RC" -eq 0 ] && [ "$OUT" = "42" ] || fail "$n" "a found PR prints its number (got '$OUT')"
pass "$n" "a found PR prints its number"

n=$((n + 1))
grep -q -- '--head my-branch' "$GH_LOG" || fail "$n" "the branch name is passed to gh"
pass "$n" "the branch name is passed to gh"

invoke "lonely-branch" ""
n=$((n + 1))
[ "$RC" -eq 0 ] && [ -z "$OUT" ] || fail "$n" "no PR is not an error (exit $RC, out '$OUT')"
pass "$n" "no PR is not an error"

n=$((n + 1))
RC=0
OUT="$(env -u GITHUB_REF_NAME PATH="${BIN}:${PATH}" "$SCRIPT" 2>&1)" || RC=$?
if [ "$RC" -eq 2 ] && printf '%s' "$OUT" | grep -q 'GITHUB_REF_NAME'; then
  pass "$n" "a missing branch name is a usage error"
else
  fail "$n" "a missing branch name is a usage error (exit $RC: $OUT)"
fi

n=$((n + 1))
"$SCRIPT" --help | grep -q 'GITHUB_REF_NAME' || fail "$n" "--help documents the env"
pass "$n" "--help documents the env"

printf '\nall %s assertions passed\n' "$TOTAL"
