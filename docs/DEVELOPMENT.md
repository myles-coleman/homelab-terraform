# Development guide

The day-to-day loop for this repository. `AGENTS.md` carries the operating rules and
boundaries; this file is the command reference.

## Prerequisites

- OpenTofu 1.11.x and Terragrunt 0.97.x — the versions pinned in `.github/workflows/deploy.yaml`.
  On NixOS: `nix shell nixpkgs#opentofu nixpkgs#terragrunt`.
- `pre-commit` and `gitleaks` on `PATH` for the git hooks.
- AWS credentials and a Tailscale connection only for plans and applies; validation needs
  neither.

```bash
pre-commit install
pre-commit run --all-files
```

## Commands

Run unit-scoped commands from the unit directory, and `--all` forms from the repository root.
`AGENTS.md` keeps the same list; keep both in step.

| Task | Command |
| --- | --- |
| Validate one unit, no credentials | `cd modules/<unit> && terragrunt init -backend=false && tofu init -backend=false && tofu validate` |
| Validate every unit | `terragrunt validate -all` |
| Plan one unit | `cd modules/<unit> && terragrunt plan -out=tfplan.tfplan` |
| Show a saved plan | `cd modules/<unit> && terragrunt show -json tfplan.tfplan` |
| Apply one unit | `cd modules/<unit> && terragrunt apply` |
| Check OpenTofu formatting | `tofu fmt -check -recursive` |
| Check HCL formatting | `terragrunt hcl format --check` |
| Post-deploy telemetry check | `./scripts/signoz-dashboard-smoke.sh` |

`terragrunt init -backend=false` stops before S3 is contacted, which is what makes the
validate path credential-free. `modules/signoz-dashboards/README.md` documents the fuller
sequence for a dashboard change.

## Credentials

Units read secrets only from the environment through `get_env(...)`. Export
`CLOUDFLARE_API_TOKEN`, `SIGNOZ_ENDPOINT`, `SIGNOZ_ACCESS_TOKEN`, `DISCORD_WEBHOOK_URL` and,
for the `argocd-*` units, `KUBECONFIG` locally. The `authentik` provider takes its token as a
sensitive input variable (`TF_VAR_authentik_token`). Never write a value into a `.tf`, `.hcl`
or `.yaml` file.

## Adding a unit

1. Create `modules/<unit>/terragrunt.hcl` with a unique state key.
2. Add an entry to `local.plan_units` in `bootstrap/oidc.tf`, and apply `bootstrap/` by hand
   from a reviewed plan so the plan role exists.
3. Apply the new unit once locally: the plan role holds no `s3:ListBucket`, so a missing state
   object answers `403 Forbidden` and surfaces as `HeadObject ... Forbidden` from `tofu init`.
   CI plans it from the second run on.
4. Add a `README.md` in the unit and list it in `README.md` under Units.

## Generated files

`modules/**/_backend.tf` and `modules/**/_provider.tf` are rewritten on every run and are
gitignored. A non-empty `git diff` after a plan means a generated file was force-added.
`bootstrap/_backend.tf` is the exception: it is hand-written plain OpenTofu.

## CI parity

CI runs the formatters, the backend-less validate (pull requests), plans every unit (branch
pushes), applies on `main`, and then runs the smoke query. Nothing here phones a cloud API
except a plan or apply you start yourself.

## Agent branches

Pushes to `refs/heads/agent/*` are validation-only: `plan` and `plan-bootstrap` skip them
because the agent PR loop opens draft PRs from those branches, and the plan-role OIDC trust
policy independently excludes the `ref:refs/heads/agent/*` subject. Only the secret-free
discovery, bootstrap format/validate, and backend-less validate paths run for an agent
branch. The bootstrap trust change is applied by hand from a reviewed plan.
