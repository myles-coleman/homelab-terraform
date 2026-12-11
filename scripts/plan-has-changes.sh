#!/usr/bin/env bash
# plan-has-changes.sh — does a saved plan change anything?
#
# The plan jobs only comment when a plan has something to report; a no-op plan
# would otherwise rewrite the comment on every push. Any action other than
# `["no-op"]` counts, which is what the inline jq did before.
#
# Usage:
#   scripts/plan-has-changes.sh modules/cloudflare/tfplan.json
#   scripts/plan-has-changes.sh --help
#
# Exit: 0 when the plan changes something; 1 when it is a no-op; 2 when the file
# is missing or is not plan JSON. The caller treats 0 as "changed" and anything
# else as "not changed", so an unreadable plan degrades exactly as before, but
# this prints why.
set -euo pipefail

usage() {
  awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' \
    "${BASH_SOURCE[0]}"
}

case "${1:-}" in
  -h|--help) usage; exit 0 ;;
esac

[ "$#" -eq 1 ] || {
  printf 'plan-has-changes: usage: plan-has-changes.sh <tfplan.json>\n' >&2
  exit 2
}

file="$1"
[ -f "$file" ] || { printf 'plan-has-changes: no such plan: %s\n' "$file" >&2; exit 2; }
command -v jq >/dev/null 2>&1 || { printf 'plan-has-changes: jq is required\n' >&2; exit 1; }

rc=0
jq -e '[.resource_changes[]? | select(.change.actions != ["no-op"])] | length > 0' \
  "$file" >/dev/null 2>&1 || rc=$?

case "$rc" in
  0) exit 0 ;;
  1) exit 1 ;;
  *)
    printf 'plan-has-changes: cannot read plan JSON: %s\n' "$file" >&2
    exit 2
    ;;
esac
