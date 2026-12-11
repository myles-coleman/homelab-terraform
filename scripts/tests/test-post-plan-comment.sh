#!/usr/bin/env bash
#
# Tests for scripts/post-plan-comment.sh, against a fake gh on PATH.
#
# Two plan jobs (units and bootstrap) shared this twenty-line block by copy. The
# contract is: one comment per module marker, rewritten on each push, with the
# marker added exactly once no matter whether the body already had it.
#
# Usage: scripts/tests/test-post-plan-comment.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
SCRIPT="$ROOT/scripts/post-plan-comment.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

BIN="${TMP}/bin"
GH_LOG="${TMP}/gh.log"
BODY_OUT="${TMP}/body"
mkdir -p "$BIN"
cat > "${BIN}/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${GH_LOG:?}"
for arg in "$@"; do
  case "$arg" in
    body=*) printf '%s' "${arg#body=}" > "${BODY_OUT:?}" ;;
  esac
done
case " $* " in
  *" --jq "*)
    [ -n "${GH_EXISTING:-}" ] && printf '%s\n' "${GH_EXISTING}"
    exit 0
    ;;
esac
exit 0
EOF
chmod +x "${BIN}/gh"

TOTAL=10
n=0
fail() { printf 'FAIL %s/%s - %s\n' "$1" "$TOTAL" "$2" >&2; exit 1; }
pass() { printf 'PASS %s/%s - %s\n' "$1" "$TOTAL" "$2"; }

MARK='<!-- terraform-plan: cloudflare -->'

invoke() { # existing body extra...
  local existing="$1" body="$2"; shift 2
  RC=0
  : > "$GH_LOG"
  : > "$BODY_OUT"
  OUT="$(printf '%s' "$body" | env -u GITHUB_REPOSITORY \
    GH_LOG="$GH_LOG" GH_EXISTING="$existing" BODY_OUT="$BODY_OUT" \
    PATH="${BIN}:${PATH}" \
    "$SCRIPT" --marker "$MARK" --pr 42 --repo o/r "$@" 2>&1)" || RC=$?
}

invoke 77 '## Plan

+ create one resource'
n=$((n + 1))
[ "$RC" -eq 0 ] || fail "$n" "an update exits 0 (exit $RC: $OUT)"
pass "$n" "an update exits 0"

n=$((n + 1))
grep -q -- '-X PATCH repos/o/r/issues/comments/77' "$GH_LOG" || fail "$n" "an existing comment is patched"
pass "$n" "an existing comment is patched"

n=$((n + 1))
if grep -q -- '-X POST' "$GH_LOG"; then fail "$n" "an update does not post a second comment"; fi
pass "$n" "an update does not post a second comment"

n=$((n + 1))
[ "$(head -1 "$BODY_OUT")" = "$MARK" ] || fail "$n" "the marker is prepended"
pass "$n" "the marker is prepended"

n=$((n + 1))
grep -q '+ create one resource' "$BODY_OUT" || fail "$n" "the plan body is kept"
pass "$n" "the plan body is kept"

invoke 77 "${MARK}
## Plan

+ one"
markers="$(awk -v m="$MARK" '$0 == m' "$BODY_OUT" | wc -l | tr -d ' ')"
n=$((n + 1))
[ "$markers" = "1" ] || fail "$n" "an existing marker is not doubled (found $markers)"
pass "$n" "an existing marker is not doubled"

invoke "" '## Plan

+ one'
n=$((n + 1))
grep -q -- '-X POST repos/o/r/issues/42/comments' "$GH_LOG" || fail "$n" "no comment creates one"
pass "$n" "no comment creates one"

invoke "" ""
n=$((n + 1))
[ "$RC" -eq 1 ] || fail "$n" "an empty body exits 1 (got $RC)"
pass "$n" "an empty body exits 1"

n=$((n + 1))
RC=0
OUT="$(printf 'x' | env PATH="${BIN}:${PATH}" "$SCRIPT" --pr 42 --repo o/r 2>&1)" || RC=$?
[ "$RC" -eq 2 ] || fail "$n" "a missing marker exits 2 (got $RC)"
pass "$n" "a missing marker exits 2"

n=$((n + 1))
RC=0
OUT="$(printf 'x' | env PATH="${BIN}:${PATH}" \
  "$SCRIPT" --marker "$(printf 'a\nb')" --pr 42 --repo o/r 2>&1)" || RC=$?
[ "$RC" -eq 2 ] || fail "$n" "a multi-line marker exits 2 (got $RC)"
pass "$n" "a multi-line marker exits 2"

printf '\nall %s assertions passed\n' "$TOTAL"
