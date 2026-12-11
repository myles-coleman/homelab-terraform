#!/usr/bin/env bash
# find-pr.sh — the open pull request whose head is this branch, or nothing.
#
# The plan jobs run on a push, so they have no pull-request payload to comment
# against. They find the branch's open PR and post the plan there.
#
# Usage:
#   GITHUB_REF_NAME=my-branch scripts/find-pr.sh
#   scripts/find-pr.sh --help
#
# Env: GITHUB_REF_NAME (required), GH_TOKEN (for gh api to authenticate).
# Exit: 0 and the number on stdout, or 0 and no output when there is none; 2 on
# a usage error. Comments must not fail a plan whose PR is simply absent.
set -euo pipefail

usage() {
  awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' \
    "${BASH_SOURCE[0]}"
}

case "${1:-}" in
  -h|--help) usage; exit 0 ;;
  "") ;;
  *) printf 'find-pr: unexpected argument: %s\n' "$1" >&2; exit 2 ;;
esac

[ -n "${GITHUB_REF_NAME:-}" ] || { printf 'find-pr: GITHUB_REF_NAME is required\n' >&2; exit 2; }
command -v gh >/dev/null 2>&1 || { printf 'find-pr: gh is required\n' >&2; exit 1; }

gh pr list --head "${GITHUB_REF_NAME}" --state open \
  --json number --limit 1 --jq '.[0].number // empty'
