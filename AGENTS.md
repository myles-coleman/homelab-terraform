# AGENTS.md

Guidance for AI coding agents working in `homelab-terraform` — the Terragrunt + OpenTofu
root that manages homelab infrastructure for `cowlab.org`.

## Layout

- `root.hcl` — shared Terragrunt root: OpenTofu binary and S3 remote state; `common-inputs.yaml` holds the shared values.
- `modules/<unit>/` — one unit and one state key each (`cloudflare`, `argocd-install`, `argocd-configure`, `s3-backups`,
  `signoz-alerts`, `signoz-dashboards`, `tailscale`); `modules/terragrunt.hcl` is the include-only stub every unit reaches
  `root.hcl` through. `argocd-install` is the cold-cluster ArgoCD seed: CI plans it but never applies it (see the
  seed-unit glossary entry).
- `bootstrap/` — plain OpenTofu, not Terragrunt: state bucket, OIDC provider, plan roles and the apply role; hand-applied.
- `scripts/` — `signoz-dashboard-smoke.sh` plus the CI helpers (`units-matrix.sh`, `plan-has-changes.sh`, `find-pr.sh`,
  `post-plan-comment.sh`, `fix-dns.sh`, `workflow-scalar-check.sh`) and their offline suites in `scripts/tests/`.
  `.github/workflows/` — validate/plan/apply (`deploy.yaml`), gitleaks (`secrets.yaml`), the generated `actions.lock`
  and `verify-lockfile.yml`.
- `docs/` — [`ARCHITECTURE.md`](docs/ARCHITECTURE.md) (units, state and trust model) and
  [`DEVELOPMENT.md`](docs/DEVELOPMENT.md) (the local loop and exact commands).

Each directory under `modules/` is its own unit with its own state key
(`${path_relative_to_include()}/terraform.tfstate`), so units apply independently and one
bad unit does not block the rest.

`bootstrap/` is applied by hand, once, before any unit — it creates the state bucket, the
GitHub OIDC provider, one read-only plan role per unit, and the administrative apply role that
everything else assumes. CI deliberately never applies it: every push plans it with
`terraform-plan-bootstrap` and comments the diff on the branch's pull request, and a human runs
`tofu apply` from the reviewed plan.

## Commands

<!-- generated:begin id=commands -->
Toolchain: OpenTofu 1.11.x and Terragrunt 0.97.x, as pinned in .github/workflows/deploy.yaml.

- Validate a unit: `cd modules/<unit> && terragrunt validate`
- Plan a unit: `cd modules/<unit> && terragrunt plan -out=tfplan.tfplan`
- Show a saved plan: `cd modules/<unit> && terragrunt show -json tfplan.tfplan`
- Apply a unit: `cd modules/<unit> && terragrunt apply`
- Validate every unit: `terragrunt validate -all`
- Apply every unit: `terragrunt apply --all --non-interactive`
- Check OpenTofu formatting: `tofu fmt -check -recursive`
- Check HCL formatting: `terragrunt hcl format --check`
- Validate with no AWS credentials: `terragrunt init -backend=false && tofu init -backend=false && tofu validate`
- Post-deploy telemetry check: `./scripts/signoz-dashboard-smoke.sh`
- Install the git hooks: `pre-commit install`
- Run every git hook: `pre-commit run --all-files`
<!-- generated:end id=commands -->

Unit-scoped commands run from that unit's directory; the `--all` forms run from the
repository root. `modules/signoz-dashboards/README.md` and
`scripts/signoz-dashboard-smoke.sh` document the fuller sequences and the environment
variables they need.

Workflow logic lives in `scripts/*.sh` (units matrix, plan-changed check, PR lookup,
plan comment, DNS fix) with offline suites in `scripts/tests/test-*.sh`; the
`scripts` job in `deploy.yaml` runs them on every pull request. `run:` blocks stay
one line or use `run: |` — a plain scalar folds its continuations.

## Domain Glossary

- **unit** — a directory with a `terragrunt.hcl` under `modules/`, owning exactly one state key.
- **`root.hcl`** — the only place the OpenTofu binary and the S3 remote state are configured.
- **generated file** — `_backend.tf` / `_provider.tf`, rewritten by Terragrunt on every run
  and gitignored: it is build output, not source.
- **`--all`** — Terragrunt flag that fans a command out to every descendant unit.
- **seed unit** — a unit CI plans but does not apply, because a human runs it once to create
  something the normal pipeline assumes exists. Only `argocd-install` today: it installs
  ArgoCD on a cold cluster, then the `argocd` Application in `homelab-cluster` owns the
  release. `deploy.yaml` excludes it from apply with `--queue-exclude-dir`, and its
  `helm_release` carries `lifecycle { ignore_changes = all }` so a stray apply cannot rewrite
  the live install. Its chart pin is therefore not authoritative — the one that matters is
  `manifests/cluster/argocd/helmfile.yaml` in the cluster repository.
- **`environment: deploy`** — the GitHub environment on the apply job. It carries one
  protection rule, a branch policy limited to `main`, and **no required reviewers**: this
  repository's plan does not support that rule, and enabling it is an account upgrade, not a
  repository change. So it bounds *where* an apply can come from; it is not an approval.
  The plan comment on the pull request is the review, and `main` applies automatically once
  it plans.
- **tailnet policy** — the Tailscale policy file (grants, `tagOwners`, hosts) in
  `modules/tailscale/tailnet.hujson`, imported from the admin console and now authoritative:
  a change to tailnet access is a diff here, not a click there. Trust credentials stay in the
  console — a node may only ask for exactly its credential's tags, so there is one credential
  per trust domain and Terraform does not manage them. See that unit's README for the two
  `tailscale_acl` defaults that stop a mistaken apply from clobbering it.
- **bootstrap project** — the ArgoCD `AppProject` the root Application runs under
  (`modules/argocd-configure/bootstrap.tf`): source `myles-coleman/homelab-cluster` only,
  destination `argocd` only, `Application` objects only, and nothing cluster-scoped. It bounds
  what the synced `manifests/bootstrap` path may create. The 46 child Applications it creates
  still run under that repository's `default` project, which this tree cannot change.
- **plan tailnet identity** — plan jobs join the tailnet as `tag:ci-plan`, separate from the
  `tag:ci` that apply and smoke use, so a branch plan does not sit in the deploy tag's ACL
  position. `cloudflare` and `s3-backups` plans join no tailnet at all: their providers reach
  only public endpoints. The grant lives in `modules/tailscale/tailnet.hujson`; the credential
  that mints the nodes is the `TS_PLAN_OAUTH_*` pair, a client tagged `tag:ci-plan` **only** — a
  node may only ask for tags that match its credential's list exactly, so a client holding both
  `tag:ci` and `tag:ci-plan` is refused for either, which is how a one-client-two-tags attempt
  took out every plan and apply. Credentials stay in the console; Terraform owns the policy.
- **plan trust anchor** — the plan roles trust only the `ref:refs/heads/*` OIDC subject, which
  only a push to a branch of this repository can present; `pull_request` runs get no AWS
  credentials at all.
- **plan role** — one per unit, `terraform-plan-<plan_role>`, so a plan can read only its own
  unit's state prefix and write only that unit's `*.tflock`. `AWS_PLAN_ROLE_ARN` is the family
  prefix `arn:aws:iam::<account>:role/terraform-plan`; the rest, `plan_role`, is the unit path
  with `/` flattened to `-`, computed by the discovery job in `deploy.yaml`. The roles
  themselves are declared in `bootstrap/oidc.tf`'s `local.plan_units`, not in a repository
  variable.
- **discovery job** — `units` in `deploy.yaml`. It lists `modules/*/terragrunt.hcl` from
  `git ls-files` and feeds the validate and plan matrices, so neither has a hand-written unit
  list. Adding a unit directory is enough for CI to validate and plan it.
- **bootstrap plan** — `plan-bootstrap` in `deploy.yaml`, plus the `bootstrap` job that
  validates and formats the directory on every run. The trust anchor is planned with
  `terraform-plan-bootstrap`, which reads `bootstrap/terraform.tfstate` and the
  `terraform-*` roles and policies and writes only that state's lock. It holds no unit
  credentials and no tailnet node. Applying `bootstrap/` is still a hand-run step.

## Workflow Dependency Lockfile

`uses:` references stay readable — `actions/checkout@v6.0.2`, not a 40-character SHA.
`.github/workflows/actions.lock` pins each of those references to a verified commit, including
the actions that a composite action calls itself, and records the source repository's numeric
identity next to it. It replaces pinning by hand inside the workflow files: for a workflow the
lockfile covers, the lockfile is the pin, and it also covers what inline SHA pinning could not.

- After adding or changing any `uses:`, run `gh actions-lock` from the repository root and
  commit the regenerated lockfile with the change. `.github/workflows/verify-lockfile.yml` runs
  `gh actions-lock --verify` on every pull request, so an un-locked reference fails CI.
- Never edit `actions.lock` by hand. It is machine-generated, and the next run overwrites it.
- Keep tags in workflows, not SHAs. A SHA written into a `uses:` is locked as a SHA, so it adds
  nothing over the lockfile entry and makes the workflow harder to read.
- Renovate regenerates the lockfile in the same pull request as an action bump; an actions PR
  should therefore change two files, the workflow and `actions.lock`. Renovate marks lockfile
  support as experimental, so check that second file when reviewing.
- The extension is pinned in `verify-lockfile.yml`, and Renovate bumps that tag with the rest.

## Boundaries

### Always

- Use `tofu`, not `terraform`: `root.hcl` sets `terraform_binary = "tofu"` and CI runs OpenTofu.
- Run unit-scoped commands from that unit's directory; run repo-wide commands from the
  repository root with `--all`.
- Open a pull request for changes under `modules/`. CI validates every unit on the PR (no
  credentials), plans every unit on each branch push and comments the diff on that branch's
  pull request; only `main` reaches apply. The unit list comes from the discovery job, so
  neither matrix in `deploy.yaml` lists modules by hand.
- Keep the formatters clean: `tofu fmt -check -recursive` (enforced by CI) and
  `terragrunt hcl format --check` (enforced by the `terragrunt_fmt` pre-commit hook).
- Keep the infrastructure arm64-compatible: the cluster is 5x Raspberry Pi 5.

### Ask first

- Changing `root.hcl`, or any `_backend.tf` state-backend configuration. Altering the bucket,
  key pattern, or region can orphan or split state.
- Adding a unit. A directory with a `terragrunt.hcl` and a non-colliding state key is picked up
  by the discovery job automatically, but it also needs an entry in `local.plan_units` in
  `bootstrap/oidc.tf` and a `bootstrap/` apply by hand: until its plan role exists, its plan
  fails to assume anything. Its state object also has to exist before CI can plan it — plan
  roles are scoped to object keys and hold no `s3:ListBucket`, and S3 answers a *missing* key
  with `403 Forbidden` rather than `404` for a caller in that position, which surfaces as
  `Error refreshing state: HeadObject ... Forbidden` from `tofu init`. So the first
  `terragrunt apply` for a new unit runs locally, and CI takes over from the second run.
  fails to assume anything.
- Changing the Tailscale tag or the credentials CI authenticates with. Each trust domain has
  its own credential (`TS_OAUTH_*` for `tag:ci`, `TS_PLAN_OAUTH_*` for `tag:ci-plan`), and a
  node may only ask for exactly its credential's tags — adding a second tag to one client
  breaks the first. The tag also has to exist in `tailnet.hujson`; a missing tag fails every
  plan job, and since `apply` needs `plan`, deploys stop too.
- Replacing the state bucket or the GitHub OIDC role in `bootstrap/`. Any change there gets a
  plan on the branch's pull request; apply it by hand, from that plan, before merging anything
  that depends on it.
- Anything that moves the `10.0.0.99` load-balancer IP or the `argocd.cowlab.org`,
  `signoz.cowlab.org`, and `dex.cowlab.org` hostnames — the cluster repo depends on them.

### Never

- Never edit `.github/workflows/actions.lock` by hand, and never leave a `uses:` change
  unaccompanied by the lockfile update `gh actions-lock` produces.
- Never hand-edit `_backend.tf` or `_provider.tf`. Terragrunt regenerates them, so the edit is
  silently lost.
- Never commit a `.tfstate`, a `tfplan.tfplan`, a `.terraform/` directory, or a generated
  `_backend.tf` / `_provider.tf`; `.gitignore` covers them all.
- Never hardcode a secret, token, or kubeconfig in HCL. Unit inputs come from environment
  variables or GitHub Actions secrets.
- Never interpolate `get_env(...)` into a `generate` block. The generating block is written to
  disk on every run, so a credential placed there is a file waiting to be committed — providers
  read their tokens from the environment themselves (`CLOUDFLARE_API_TOKEN`,
  `SIGNOZ_ACCESS_TOKEN`).
- Never run `apply` or `destroy` against `main` outside CI, and never `apply --all` by hand.
- Never let a `pull_request` run hold AWS credentials. Its OIDC subject is
  `repo:<owner>/<repo>:pull_request` whether the head branch is in this repository or a fork,
  so it cannot express "same repository only"; the plan role trusts `ref:refs/heads/*` instead.
- Never treat the `deploy` environment as an approval step. It has no required reviewers, so
  merging to `main` *is* the decision to apply, and the plan comment on the pull request is
  the only thing that will ever ask you to look. Read it before you merge; nothing asks again.

## Generated / Do-Not-Touch Paths

Terragrunt writes these on every run, and the generating blocks use
`if_exists = "overwrite_terragrunt"`, so manual edits are disposable:

- `modules/**/_backend.tf` — generated from the `remote_state` block in `root.hcl`.
- `modules/**/_provider.tf` — generated from each unit's `generate "provider"` block.
- `.terragrunt-cache/`, `.terraform/` — ignored entirely; never edit or commit them.

None of them are tracked. Nothing under `modules/` needs them in a cold checkout: Terragrunt
writes them before it invokes OpenTofu, into the unit directory on pre-1.0 releases and into
`.terragrunt-cache/` from 1.0 on. They were committed once, which is why a `git diff` after a
run used to be meaningful; now it must be empty, and a non-empty one means someone force-added
a generated file. Change the generating block and the next run produces the new file.
`bootstrap/_backend.tf` is the exception: it is hand-written plain OpenTofu, not generated.

## Secret Handling

- Configuration reads secrets only through `get_env(...)`: `CLOUDFLARE_API_TOKEN`,
  `GOOGLE_OAUTH_CLIENT_ID`, `GOOGLE_OAUTH_CLIENT_SECRET`, `ALLOWED_EMAILS`,
  `SIGNOZ_ENDPOINT`, `SIGNOZ_ACCESS_TOKEN`, and `KUBECONFIG` (base64, `argocd-*` units only).
  One exception: the `authentik` provider marks its token as a required argument and does
  not read an environment variable itself, so that unit declares a sensitive input variable
  and CI passes it as `TF_VAR_authentik_token`. The value still never reaches a file or state.
- `GOOGLE_SITE_VERIFICATION` is the one `get_env` value that is **not** a secret: it is the
  public Search Console token published as an apex TXT record by the `cloudflare` unit. It
  comes from a repository variable, and an empty value creates no record.
- In CI these come from GitHub Actions secrets and variables; locally, export them in the
  shell. Never write a value into a `.tf`, `.hcl`, or `.yaml` file.
- `ALLOWED_EMAILS` is a repository **secret**, not a variable, and it is the only input to the
  Cloudflare Access allow policy. `modules/cloudflare/_variables.tf` rejects an empty or
  malformed list at plan time, so deleting the secret fails the plan instead of applying a
  policy that admits nobody — do not relax that validation to make a plan pass.
- `SIGNOZ_ACCESS_TOKEN` and `CLOUDFLARE_API_TOKEN` are read by their providers directly from
  the environment, so they stay out of `_provider.tf` and Terraform state. Keep it that way:
  the generated provider blocks are `provider "cloudflare" {}` and
  `provider "signoz" { endpoint = ... }`, with no credential line.
- `gitleaks` is the gate that matches credential shapes: as the `gitleaks-system` pre-commit
  hook (`gitleaks` must be on PATH) and over the full history in
  `.github/workflows/secrets.yaml`, which has no `paths` filter on purpose. `detect-private-key`
  also runs, and `.gitignore` covers `.env`. If a new secret is needed, add it as an Actions
  secret and reference it from the `deploy.yaml` env block — not from a committed file.

## Change workflow

- **Branches**: `<type>/<short-slug>` (`fix/plan-role-scope`, `feat/new-unit`), one topic per branch.
- **Commits**: conventional commits (`feat:`, `fix:`, `chore:`, `docs:`, `ci:`), scoped to the unit
  where it helps (`fix(cloudflare): ...`); 76 of the last 78 subjects already follow this.
- **Agent-assisted commits**: end the message with `Co-Authored-By: opencode <agent@opencode.ai>`
  so the history records where an agent did the work.
- **Before a PR**: `tofu fmt -check -recursive`, `terragrunt hcl format --check`, and the
  backend-less validate in each changed unit — see `docs/DEVELOPMENT.md` for the exact sequence.
- **Docs stay current**: update `README.md`, `docs/ARCHITECTURE.md` and the affected unit README in
  the same change. A stale doc is a bug, and CI does not catch it.

