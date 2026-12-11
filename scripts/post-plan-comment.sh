#!/usr/bin/env bash
# post-plan-comment.sh — post or rewrite one module's plan comment.
#
# Reads the rendered plan Markdown on stdin and upserts it against a stable
# marker, so a later push rewrites the same comment instead of stacking another
# one. The marker is prepended when the body does not already start with it, so
# a body from the commenter action (which has no marker) and a body that already
# carries one both end up with exactly one.
#
# Usage:
#   printf '%s' "$PLAN_BODY" | scripts/post-plan-comment.sh \
#     --marker '<!-- terraform-plan: cloudflare -->' --pr 42
#   scripts/post-plan-comment.sh --help
#
# Env: GH_TOKEN (required for gh api), GITHUB_REPOSITORY unless --repo is given.
# Exit: 0 when created or updated; 2 on a usage error or an empty body; 1 when
# gh fails.
set -euo pipefail

usage() {
  awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' \
    "${BASH_SOURCE[0]}"
}

die() { printf 'post-plan-comment: %s\n' "$*" >&2; exit 1; }
die_usage() { printf 'post-plan-comment: %s\n' "$*" >&2; usage >&2; exit 2; }

marker=""
pr=""
repo="${GITHUB_REPOSITORY:-}"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --marker)
      [ "$#" -ge 2 ] || die_usage "--marker needs a value"
      marker="$2"; shift 2 ;;
    --pr)
      [ "$#" -ge 2 ] || die_usage "--pr needs a value"
      pr="$2"; shift 2 ;;
    --repo)
      [ "$#" -ge 2 ] || die_usage "--repo needs a value"
      repo="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) die_usage "unknown argument '$1'" ;;
  esac
done

[ -n "$marker" ] || die_usage "--marker is required"
[ -n "$pr" ] || die_usage "--pr is required"
[ -n "$repo" ] || die_usage "no repository: pass --repo or set GITHUB_REPOSITORY"
case "$marker" in
  *$'\n'*) die_usage "--marker must be a single line" ;;
esac

body="$(cat)"
[ -n "$body" ] || die "no plan body on stdin"
command -v gh >/dev/null 2>&1 || die "gh is required but not on PATH"

if [ "${body#"$marker"}" = "$body" ]; then
  body="${marker}"$'\n'"${body}"
fi

# gh's --jq is a program with no argument channel, so the marker is escaped into
# the expression. Quotes and backslashes cover the HTML-comment markers used
# here; a newline is rejected above.
jq_marker="${marker//\\/\\\\}"
jq_marker="${jq_marker//\"/\\\"}"

existing="$(gh api --paginate \
  "repos/${repo}/issues/${pr}/comments" \
  --jq ".[] | select(.body | startswith(\"${jq_marker}\")) | .id" \
  | tail -n 1)"

if [ -n "$existing" ]; then
  gh api -X PATCH "repos/${repo}/issues/comments/${existing}" \
    -f body="$body" >/dev/null
  printf 'Updated plan comment %s\n' "$existing"
else
  gh api -X POST "repos/${repo}/issues/${pr}/comments" \
    -f body="$body" >/dev/null
  printf 'Created plan comment\n'
fi
