# signoz-alerts

Sandbox + Strata detection rules for SigNoz, managed with Terragrunt + OpenTofu
using the official [`SignNoz/signoz`](https://registry.terraform.io/providers/SigNoz/signoz/latest)
provider (v0.1.5).

This is a sibling of `signoz-dashboards`, not an extra unit inside it: alert
rules and dashboards have separate lifecycles, and a broken alert should not
block a dashboard apply (or the reverse).

## Rules

| Resource | Signal | Backing series / source |
| --- | --- | --- |
| `sandbox_pod_restarted` | Sandbox pod up less than 10 minutes | `k8s.pod.uptime` via kubeletstats |
| `strata_scrape_down` | Strata `/metrics` scrape returned `up=0` | `up` builder query filtered by `service.name=strata` |
| `sandbox_telemetry_not_ready` | The collector pod is not Ready | `k8s.container.ready` in `sandbox-telemetry` |
| `sandbox_conntrack_pressure` | Guest conntrack entries > 80% of 131072 | `node_nf_conntrack_entries` from node-exporter |
| `squid_denied_egress` | Sandbox tried to egress to a host outside the Squid allowlist (only opencode.ai is allowed) | Squid container log `TCP_DENIED` |
| `game_panel_authentik_credential_error` | Game panel Authentik JWT verification failing closed | `games-panel` log JSON with `event=credential_error` and `component=authentik` |
| `game_panel_signoz_credential_error` | Game panel SigNoz viewer key missing/expired/rejected | `games-panel` log JSON with `event=credential_error` and `component=signoz` |

The rules reference the `homelab-alerts-discord` channel. That channel is managed
by the `signoz-dashboards/homelab-overview` unit, which owns the notification-channel
lifecycle. It points at the cluster-internal `alert-relay` Service in
`homelab-cluster`; the relay translates SigNoz's Alertmanager webhook payload into
a Discord message for `#homelab-alerts`. The rules API requires at least one
channel, so do not remove the channel while these rules exist, and keep the
display name aligned with the resource in `homelab-overview`. SigNoz v0.149.0
serves the v2 channel API; the previous 0.139.0 workaround is gone.

## Why some issue #74 signals are not here

- **Strata 401 rate** — Strata exposes no auth-failure counter, and it does not
  log rejected requests. A rule on a series that does not exist would be worse
  than no rule. Upstream instrumentation or an engine-image wrapper is the
  prerequisite.
- **gVisor `runsc` OOM/start failures** — the debug logs are on the guest volume
  `/var/lib/runsc-logs` and are not ingested yet. The pod-restart rule covers the
  observable symptom in the meantime.
- **Sustained sandbox egress outside the proxy path** — the guest nftables filter
  drops silently. The conntrack rule is the available saturation proxy.

## Configuration

The unit reads the endpoint directly (`find_in_parent_folders` does not look in the current directory, so there is no same-directory `common.hcl`). The apply generates `_provider.tf`:

- `SIGNOZ_ENDPOINT` (default `https://signoz.cowlab.org`)
- `SIGNOZ_ACCESS_TOKEN` — read by the provider from the environment, never
  written to `_provider.tf` or state.

See the API-key runbook in the cluster repo:
`homelab-cluster/docs/operator-guide/runbooks/signoz-dashboard-api-key.md`.

## Local validation

The unit is discovered by `deploy.yaml` automatically (any
`modules/*/terragrunt.hcl`). Without AWS credentials, validate the schema
directly:

```bash
tofu fmt -check -recursive
tofu init -backend=false
tofu validate
```
