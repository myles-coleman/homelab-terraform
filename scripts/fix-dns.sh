#!/usr/bin/env bash
# fix-dns.sh — make the runner resolve public names after Tailscale routes.
#
# Accepting tailnet routes breaks systemd-resolved: its 127.0.0.53 stub stops
# answering, and every AWS call in a long job fails with "lookup
# sts...:53: i/o timeout". Writing /etc/resolv.conf alone is not enough because
# systemd-resolved owns that path and rewrites it within seconds, so this drops
# the stub, installs a plain file, and fails fast instead of burning minutes in
# provider retries.
#
# This block was copy-pasted into three jobs; the derived probe list is the part
# that changes when a unit adds an endpoint, so it is testable here.
#
# Usage:
#   AWS_REGION=us-west-1 scripts/fix-dns.sh
#   AWS_REGION=us-west-1 SIGNOZ_ENDPOINT=https://signoz.cowlab.org \
#     scripts/fix-dns.sh --dry-run
#   scripts/fix-dns.sh --help
#
# Env: AWS_REGION (required), SIGNOZ_ENDPOINT (optional).
# --dry-run prints the resolv.conf it would write and the names it would resolve
# without touching the system, so the derivation can be asserted offline.
#
# Exit: 0 when every probe resolves; 1 when one does not.
set -euo pipefail

usage() {
  awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' \
    "${BASH_SOURCE[0]}"
}

dry_run=0
case "${1:-}" in
  -h|--help) usage; exit 0 ;;
  --dry-run) dry_run=1 ;;
  "") ;;
  *) printf 'fix-dns: unknown argument: %s\n' "$1" >&2; exit 2 ;;
esac

[ -n "${AWS_REGION:-}" ] || { printf 'fix-dns: AWS_REGION is required\n' >&2; exit 2; }

probes=("sts.${AWS_REGION}.amazonaws.com")
if [ -n "${SIGNOZ_ENDPOINT:-}" ]; then
  probes+=("${SIGNOZ_ENDPOINT#https://}")
fi

if [ "$dry_run" -eq 1 ]; then
  echo 'resolv.conf:'
  printf 'nameserver 8.8.8.8\nnameserver 8.8.4.4\n'
  echo 'probe:'
  printf '%s\n' "${probes[@]}"
  exit 0
fi

sudo systemctl disable --now systemd-resolved 2>/dev/null || true
sudo rm -f /etc/resolv.conf
printf 'nameserver 8.8.8.8\nnameserver 8.8.4.4\n' | sudo tee /etc/resolv.conf > /dev/null

for probe in "${probes[@]}"; do
  ok=0
  for attempt in 1 2 3 4 5; do
    if getent hosts "$probe" >/dev/null; then
      ok=1
      break
    fi
    echo "DNS not ready for ${probe} (attempt ${attempt}/5); retrying in 3s"
    sleep 3
  done
  if [ "$ok" -ne 1 ]; then
    echo "DNS failed for ${probe}; /etc/resolv.conf:"
    cat /etc/resolv.conf
    exit 1
  fi
done
