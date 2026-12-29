# Architecture

This repository is the infrastructure layer for `cowlab.org`: a Terragrunt root over
OpenTofu units that own DNS, identity, backup storage, the tailnet policy, ArgoCD's
installation and its bootstrap handoff, and the SigNoz dashboards and alerts. It does not
own the cluster manifests (that is `homelab-cluster`) or the host operating system (that is
`nixos`).

## Units and state

Every directory under `modules/` is an independent unit with its own state key,
`${path_relative_to_include()}/terraform.tfstate` in the `myles-homelab-tfstate` bucket.
Units reach `root.hcl` through `modules/terragrunt.hcl`, which is the only include stub;
`root.hcl` is the only place the OpenTofu binary and the S3 remote state are configured.

| Unit | Owns |
| --- | --- |
| `cloudflare` | The zone, DNS records, and the tunnel and its wildcard ingress rule. |
| `argocd-install` | ArgoCD's namespace, Helm release and OIDC client secret. |
| `argocd-configure` | The ArgoCD `bootstrap` AppProject and Application that hand off to `homelab-cluster`. |
| `aws-cost` | The read-only IAM user and policy for the cost exporter CronJob in `homelab-cluster`; `ce:GetCostAndUsage` only. |
| `s3-backups` | The backup bucket (`longhorn-backups/` and `vaultwarden/` prefixes), lifecycle retention for Vaultwarden objects, and separate scoped IAM users/policies for Longhorn and Vaultwarden backups. |
| `signoz-alerts` | SigNoz detection rules for node health/capacity, longhorn storage/backups, certificate expiry/readiness (agent mTLS and wildcard), foundation pod failure states, sandbox, Strata, game panel, and ClickHouse capacity. |
| `signoz-dashboards` | One dashboard per unit: cluster, network, thermal, sandbox runtime, Strata, agent traces, costs; owns the SigNoz notification channels. |
| `tailscale` | The tailnet policy file (grants, tags, hosts) and the OAuth clients CI uses. |
| `bootstrap/` | Plain OpenTofu, hand-applied: state bucket, GitHub OIDC provider, one plan role per unit, the apply role. |

Terragrunt rewrites `modules/**/_backend.tf` and `modules/**/_provider.tf` on every run and
they are gitignored; see `AGENTS.md` for the do-not-touch list.

## Trust model

CI holds no long-lived AWS keys. GitHub OIDC is the only credential path:

- Every plan job assumes a per-unit role, `terraform-plan-<unit-slug>`, scoped to that unit's
  state prefix (read) and its `*.tflock` (write). Planning one unit cannot read another's state.
- Plan roles trust only the `ref:refs/heads/*` subject, which only a push to a branch of this
  repository can present. `pull_request` runs get no AWS credentials at all, because their
  OIDC subject cannot distinguish a fork from a same-repository branch.
- The apply job runs under the `deploy` environment, branch-bounded to `main`. It carries no
  required reviewers by design: merging to `main` is the decision to apply, and the plan
  comment on the pull request is the review.
- Plan jobs join the tailnet as `tag:ci-plan`; apply and the smoke query use `tag:ci`. The
  grant and both tags live in `modules/tailscale/tailnet.hujson`, and each tag has its own
  OAuth client because a node may request only the tags its credential lists exactly.

## Delivery flow

`.github/workflows/deploy.yaml` is the single delivery path:

1. `units` discovers `modules/*/terragrunt.hcl` with `git ls-files` and feeds the validate
   and plan matrices, so a new unit needs no workflow edit.
2. On a pull request: formatters and a backend-less validate for every changed unit, with no
   cloud credentials and no repository secrets. `bootstrap/` is validated too.
3. On a push to a branch: plan every unit and comment the diff on that branch's pull request;
   `bootstrap/` is planned with the `terraform-plan-bootstrap` role.
4. On `main`: apply, then run the SigNoz smoke query.

`.github/workflows/secrets.yaml` runs gitleaks over the full history on every push and pull
request, with no path filter. Local hooks repeat the formatting and secret checks; see
`docs/DEVELOPMENT.md`.

## Boundaries

- `root.hcl` and any state-backend change is an "ask first" change: altering the bucket, key
  pattern or region can orphan or split state.
- Moving `10.0.0.99` (MetalLB) or `10.0.0.200` (kube-vip), or the `argocd.`, `signoz.` and
  `dex.` hostnames, breaks the cluster repository. Coordinate it there first.
- The infrastructure must stay arm64-compatible: the cluster is five Raspberry Pi 5 nodes
  plus one amd64 sandbox microVM.
