# modules/authentik

Declarative Authentik configuration: groups, forward-auth proxy providers, the
applications that use them, and the Traefik outpost. It does **not** deploy
Authentik — the server, Postgres, and Redis come from `manifests/cluster/authentik/`
in `myles-coleman/homelab-cluster`, and this unit configures the running instance
over its API.

## Authorization model

| Object | Purpose |
|---|---|
| `authentik_group` | group per `var.groups` key |
| `data.authentik_group` | group per `var.existing_groups` key, read but not managed |
| `authentik_provider_proxy` | one proxy provider per application, `forward_single` by default |
| `authentik_application` | the app itself; no `group` field, so it is not auto-published to anyone |
| `authentik_policy_binding` | one per (application, group) pair, or one any-authenticated binding for an app that admits every enrolled user |
| `authentik_outpost` | the proxy outpost the Traefik forwardAuth middleware calls |

An application with an empty `groups` list and `any_authenticated` unset gets
**no** policy binding, so `policy_engine_mode = "any"` admits nobody. Setting
`any_authenticated = true` binds an expression policy that admits any active,
authenticated user; no application uses it at present — the launcher is gated by
`homelab` like everything else. Adding an app to this file does not expose it
either way: the app's Traefik `HTTPRoute` must also carry the `authentik`
middleware, and the Cloudflare tunnel must route its hostname.

## Enrollment

Enrollment is **open**: the Google source accepts any Google account. The new
account is created with no groups, so it reaches **nothing** — including
`home.cowlab.org`, which is behind `homelab` like every other application. The
first request after enrollment is a `403`, and that is the intended state: the
Authentik user list is where a signup is seen (and notified, see
`notifications.tf`), and the operator adds the person to `homelab` when access is
granted.

Two invariants keep that funnel safe:

- The enrollment blueprint in `homelab-cluster` must **not** set
  `create_users_group`. Auto-adding every enrollee to `homelab` would turn open
  signup into access to every gated application.
- An enrolled account is created as `user_type: internal`, so it can use its own
  Authentik profile; it is not an administrator and is in no
  group by default.

Because signup is public, the login and flow endpoints are rate limited at the
Cloudflare edge, and the enrollment flow carries a managed challenge. The
Authentik-native CAPTCHA stage is stronger but needs a Turnstile widget and both
keys provisioned through Vaultwarden; it is a follow-up, not a substitute.

### Enrollment notifications

`notifications.tf` creates a **local** notification transport, an Event Matcher
policy for `authentik.core` / `authentik_core.user` / `model_created`, and a
notification rule whose destination is the built-in `authentik Admins` group. A
new account raises a notice in Authentik's notification bell for those admins;
no SMTP or webhook is required. Moving it to email or a chat webhook is a
transport change, not a rule change.

## Prerequisites, in order

1. **Authentik is running and reachable.** This unit's provider talks to
   `authentik_url` over the tailnet; a plan from a GitHub runner resolves
   `auth.cowlab.org` to `10.0.0.99` and needs the tailnet node the plan job
   already brings up.
2. **`AUTHENTIK_TOKEN` exists** as a GitHub Actions secret. Create an API token in
   Authentik (Directory → Tokens, or a dedicated service account) and store it.
   `deploy.yaml` maps it to `TF_VAR_authentik_token`, so OpenTofu resolves the
   `token` argument at run time. The provider marks `token` as required and does
   not read an environment variable itself, so the variable reference is what
   keeps the value out of `_provider.tf` and state.
3. **The unit is registered with bootstrap.** Add `modules/authentik` to
   `local.plan_units` in `bootstrap/oidc.tf`, then apply `bootstrap/` by hand so
   the `terraform-plan-authentik` role exists. Without it the plan fails to
   assume a role.
4. **First apply runs locally.** Plan roles are scoped to object keys and hold no
   `s3:ListBucket`; S3 answers a missing key with `403`, not `404`, which surfaces
   as `Error refreshing state: HeadObject ... Forbidden`. Run the first
   `terragrunt apply` from a workstation with the token exported, then CI takes
   over from the second run.

## Workflow

```sh
export TF_VAR_authentik_token=...   # never commit this
cd modules/authentik
terragrunt init -backend=false && tofu init -backend=false && tofu validate
terragrunt plan
terragrunt apply                  # local first apply only
```

After that, CI plans every branch push and applies from `main`.

## Applications that keep their own login

Some backends authenticate independently of Authentik. When that authentication is
HTTP Basic, the outpost can satisfy it: set `basic_auth = { enabled = true }` on the
application and the outpost returns an `Authorization` header on the auth response.
The Traefik middleware in that application's namespace must also list `authorization`
in `authResponseHeaders`, or the credential stops at the ingress and the backend
answers `401` behind a successful login.

The credential itself is read from the allowed group's `app_username` /
`app_password` attributes (configurable per application). Those attributes are a
secret, so such a group is **not** declared under `groups` — it is listed under
`existing_groups` and created in the UI instead. That is deliberate: managing it here
would put the password in this unit's state, which is the one thing every other
credential in this repository is arranged to avoid.

## Adding an application

1. Add an entry to `applications` in `terragrunt.hcl` with `external_host` and
   the `groups` allowed to reach it. `any_authenticated = true` is available for
   an app that must be reachable by any enrolled account, but nothing currently
   uses it and the two are mutually exclusive.
2. Declare any new group under `groups`; a reference to an undeclared group fails
   the `check` block in `policies.tf`. If the group already exists and holds
   secret attributes, list it under `existing_groups` instead.
3. Add the `authentik` forwardAuth middleware to that app's `HTTPRoute` in the cluster repo —
   specifically, a namespace-local copy of `manifests/cluster/traefik/middleware-authentik.yaml`
   in the route's own namespace (Traefik resolves `ExtensionRef` in the route's namespace), plus
   the `/outpost.goauthentik.io` route and a `ReferenceGrant` entry in
   `homelab-cluster/manifests/cluster/authentik/referencegrant-outpost.yaml`. Route the hostname
   through the tunnel. If the application
   keeps its own HTTP Basic auth, also add `authorization` to that namespace's
   middleware copy and set `basic_auth` on the application here.
4. Outpost configuration is derived: the `authentik_outpost` resource rebuilds its
   `protocol_providers` list from every provider, so no manual outpost edit is
   needed.

## Related

- Server and outpost deployment: `homelab-cluster/manifests/cluster/authentik/`
- Traefik middleware: `homelab-cluster/manifests/cluster/traefik/middleware-authentik.yaml`
