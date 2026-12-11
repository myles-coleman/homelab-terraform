#!/usr/bin/env bash
# units-matrix.sh — turn a list of unit manifests into the CI matrix.
#
# Reads repository-relative paths on stdin (the workflow pipes
# `git ls-files 'modules/*/terragrunt.hcl'` in) and prints the JSON the plan and
# validate matrices consume. `plan_role` is the unit path with `/` flattened to
# `-`, which is the name bootstrap/oidc.tf gives the role; workflow expressions
# have no `replace()`, so it has to be computed here.
#
# An empty include list is a GitHub error, not an empty fan-out, so it fails
# rather than emitting `{"include":[]}`.
#
# Usage:
#   git ls-files 'modules/*/terragrunt.hcl' | scripts/units-matrix.sh
#   scripts/units-matrix.sh --help
#
# Exit: 0 and one line of JSON on stdout; 1 when no unit is found; 2 on a usage
# error.
set -euo pipefail

usage() {
  awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' \
    "${BASH_SOURCE[0]}"
}

case "${1:-}" in
  -h|--help) usage; exit 0 ;;
  "") ;;
  *) printf 'units-matrix: unexpected argument: %s\n' "$1" >&2; exit 2 ;;
esac

command -v jq >/dev/null 2>&1 || { printf 'units-matrix: jq is required\n' >&2; exit 1; }

filtered="$(grep -E '^modules/[^/]+(/[^/]+)*/terragrunt\.hcl$' || true)"

matrix="$(
  printf '%s\n' "$filtered" \
    | sed -e 's|^modules/||' -e 's|/terragrunt.hcl$||' \
    | jq -R -s -c '{include: (split("\n") | map(select(length > 0)) | sort
                            | map({module: ., plan_role: (gsub("/"; "-"))}))}'
)"

if [ "$(jq '.include | length' <<<"${matrix}")" -eq 0 ]; then
  printf 'units-matrix: no units found under modules/; nothing would be validated or planned\n' >&2
  exit 1
fi

printf '%s\n' "$matrix"
