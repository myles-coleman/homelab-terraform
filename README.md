# homelab-terraform

Terragrunt + OpenTofu root for the `cowlab.org` homelab. Every directory under `modules/` is
an independent unit with its own S3 state key, so units apply independently.

`bootstrap/` is plain OpenTofu, applied by hand once before any unit: it creates the state
bucket, the GitHub OIDC provider, one read-only plan role per unit, and the apply role
everything else assumes. CI plans it on every push but never applies it — a human runs
`tofu apply` from the reviewed plan.

CI:

- `deploy.yaml` runs the formatters and a backend-less validate on a pull request, plans every
  unit on each branch push and comments the diff on that branch's pull request, then applies on
  `main` and runs a telemetry smoke query.
- `secrets.yaml` scans the full history with gitleaks on every push and pull request.
- `security.yaml` runs Trivy's config scanner, blocking on HIGH or CRITICAL findings.

The unit list is discovered with `git ls-files`, so a new `modules/<unit>/terragrunt.hcl` needs
no workflow edit. Merging to `main` is the decision to apply: the `deploy` environment is
bounded to `main` but has no required reviewers, so the plan comment on the pull request is the
review.

## Requirements

- OpenTofu 1.11.x and Terragrunt 0.97.x, the versions pinned in
  `.github/workflows/deploy.yaml`.
- AWS credentials able to read the `myles-homelab-tfstate` bucket and assume the Terraform
  role.
- A Tailscale connection. The endpoints the units use are private: `10.0.0.99` (MetalLB) and
  `10.0.0.200` (kube-vip, the Kubernetes API). Public `*.cowlab.org` names resolve to
  `10.0.0.99`.

## Usage

A fresh clone needs the pinned toolchain, the git hooks, and one backend-less validate:

```bash
nix shell nixpkgs#opentofu nixpkgs#terragrunt -c terragrunt --version
pre-commit install
pre-commit run --all-files

cd modules/signoz-alerts
terragrunt init -backend=false && tofu init -backend=false && tofu validate
```

That validate path needs no AWS credentials. `docs/DEVELOPMENT.md` covers the full local loop;
`docs/ARCHITECTURE.md` explains the unit, state and trust model.

Unit-scoped commands run from the unit directory; the `--all` forms run from the repository
root and fan out to every unit:

```bash
cd modules/cloudflare
terragrunt plan -out=tfplan.tfplan
terragrunt apply
```

```bash
terragrunt validate -all
terragrunt apply --all --non-interactive
```

CI enforces `tofu fmt -check -recursive`, and a pre-commit hook enforces
`terragrunt hcl format --check`. The hooks also run gitleaks on staged files, so `gitleaks`
has to be on `PATH` (`nix shell nixpkgs#gitleaks`); CI installs its own pinned release.

Units read secrets only from the environment via `get_env(...)`: locally, export them; in CI
they come from GitHub Actions secrets. `AGENTS.md` lists every variable and the rest of the
operating rules.

## Layout

```
root.hcl                       # shared Terragrunt root: OpenTofu binary + S3 remote state
common-inputs.yaml             # shared values read by the units
bootstrap/                     # hand-applied: state bucket, OIDC provider, plan roles (CI plans)
modules/terragrunt.hcl         # include-only stub that points units at root.hcl
modules/<unit>/                # one state key per unit
docs/                          # ARCHITECTURE.md, DEVELOPMENT.md
scripts/signoz-dashboard-smoke.sh
.github/workflows/             # deploy, secrets, security, action lockfile
```

## Generated files

Terragrunt rewrites `modules/**/_backend.tf` and `modules/**/_provider.tf` on every run
(`if_exists = "overwrite_terragrunt"`), so hand edits are lost. They are build output and are
gitignored rather than committed: Terragrunt writes them before OpenTofu runs, into the unit
directory on pre-1.0 releases and into `.terragrunt-cache/` from 1.0 on. A non-empty `git diff`
after a run means a generated file was force-added. The generate blocks never interpolate a
credential, so nothing that depends on the environment can reach the tree.

[`AGENTS.md`](AGENTS.md) carries the operating boundaries and glossary;
[`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) and
[`docs/DEVELOPMENT.md`](docs/DEVELOPMENT.md) carry the design and the day-to-day commands.
