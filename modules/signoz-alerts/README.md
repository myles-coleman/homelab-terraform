# signoz-alerts

Cluster, sandbox, Strata, and storage detection rules for SigNoz, managed with
Terragrunt + OpenTofu using the official
[`SignNoz/signoz`](https://registry.terraform.io/providers/SigNoz/signoz/latest)
provider (v0.1.7).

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
| `node_not_ready` | Kubernetes node condition Ready is 0 | `k8s.node.condition_ready` from kubeletstats |
| `node_memory_pressure` | Node available memory < 10% of allocatable | `k8s.node.memory.available` / `k8s.node.allocatable_memory` |
| `node_filesystem_usage` | Node root filesystem > 85% used | `k8s.node.filesystem.available` / `k8s.node.filesystem.capacity` |
| `pvc_usage_high` | Any PersistentVolumeClaim > 90% used | `k8s.volume.available` / `k8s.volume.capacity` with `k8s.volume.type=persistentVolumeClaim` |
| `node_thermal_high` | Pi 5 CPU zone > 80 C | `node_thermal_zone_temp` from node_exporter |
| `longhorn_volume_unhealthy` | Longhorn volume robustness degraded or faulted | `longhorn_volume_robustness{state=~"degraded|faulted"}` scraped from `longhorn-manager` pods |
| `longhorn_backup_overdue` | Last successful Longhorn backup > 48h old or never (excludes the deliberately unbacked-up ClickHouse telemetry PVC) | `time() - longhorn_volume_last_backup_at` scraped from `longhorn-manager` pods |
| `agent_mtls_leaf_certificate_expiring` | Agent validator/publisher leaf expires in < 7 days | `time() - certmanager_certificate_expiration_timestamp_seconds{namespace=~"agent-validator|agent-publisher"}` |
| `agent_mtls_ca_certificate_expiring` | `agent-mtls-ca` expires in < 30 days | `time() - certmanager_certificate_expiration_timestamp_seconds{namespace="cert-manager",name="agent-mtls-ca"}` |
| `cert_manager_certificate_not_ready` | Any cert-manager Certificate reports Ready=False | `certmanager_certificate_ready_status{condition="False"} > 0` for the full 5m window |
| `traefik_wildcard_certificate_expiring` | Internal `cowlab-wildcard` certificate expires in < 7 days | `time() - certmanager_certificate_expiration_timestamp_seconds{namespace="traefik",name="cowlab-wildcard"}` |
| `core_pod_container_failure_state` | Foundation namespace pod container is in CrashLoopBackOff, CreateContainerConfigError, ImagePullBackOff, ErrImagePull, ContainerCannotRun, or OOMKilled | `k8s.container.status.reason` (value 1 for the current failure reason) |
| `production_app_availability` | A production-tier or remote-homepage Deployment stays below desired available replicas for 5 minutes (zero available or degraded) | `k8s.deployment.available / k8s.deployment.desired` for home-remote, external-proxy, mexico, authentik server/worker/outpost, seerr, open-webui, and copyparty Deployments |

Node/capacity, Longhorn, certificate and pod-health rules use
`homelab-alerts-discord`. Longhorn metrics require the `longhorn-manager` pod
scrape annotations and the `longhorn-system` namespace allowlist in
`homelab-cluster/manifests/cluster/signoz-k8s-infra/`. The certificate rules
also require `homelab-cluster#345`, which adds `signoz.io/scrape` annotations
to the `cert-manager` controller pod and adds `cert-manager` to that namespace
allowlist: **merge the cluster scraping PR first**, then this unit, so
`certmanager_certificate_*` series exist when the rules are created.

Certificate expiry uses `all_the_times` over the 5m window: leaves renew at
`renewBefore=168h` and the CA at `720h`, so the remaining lifetime briefly dips
below 7d/30d while cert-manager renews; only a renewal that stays behind the
threshold pages. The internal wildcard rule is an early 7-day warning ahead of
Gatus's 48h external certificate checks. `core_pod_container_failure_state`
intentionally uses `k8s.container.status.reason` rather than absolute
`k8s.container.restarts` (cumulative; longhorn engine-image pods sit above 900
from historical restarts and the gauge resets on pod replacement) or
`k8s.container.ready` (0 for completed Job/CronJob pods and old ReplicaSet pods,
so a ready-based rule needs a phase join or noisy exceptions). A singleton
rollout or node-reboot restart that returns to Running does not set a failure
reason and does not alert.
The node thresholds are chosen against current healthy levels (nodes sit near
60% memory available and below 60 C; node2's past incident hit 79 MiB free).

`production_app_availability` uses `k8s.deployment.available` and
`k8s.deployment.desired` with `all_the_times` over the 5m rolling window, so a
short rolling-update dip below the requested replica count does not page, but a
deployment that stays degraded or at zero available does. The workload list is
the production-tier labelled set (`home-remote`, `external-proxy`, `mexico`,
`authentik-outpost`) plus the remote-homepage apps still blocked on stateful
migrations (`seerr`, `open-webui`, `copyparty`) and Authentik's `server`/`worker`;
promote or remove entries together with
`homelab-cluster/docs/reference/production-tier.md` and
`scripts/verify/verify-production-tier.py`. Jellyfin is off-cluster and is
checked by Gatus's direct `/health` endpoint in `homelab-cluster` instead.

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
