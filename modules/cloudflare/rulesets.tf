# Edge protection for the Authentik login surface.
#
# The login page has to be publicly reachable — it is what issues logins for
# every other host — so the useful controls are throttling and a challenge on the
# admin interface rather than blocking the host.
#
# /api/ is deliberately excluded from both rules. The authentik Terraform
# provider talks to https://auth.cowlab.org/api/v3/ from CI, and a challenge
# or a throttle there breaks plan and apply instead of protecting anything.

# Per-IP rate limit on the entry points an unauthenticated visitor can hit: the
# OAuth start/callback and the flow executor. This zone's plan only allows a
# 10-second period and a 10-second mitigation timeout, so use 10 requests per
# 10 seconds (~60/min) and a 10-second block: far above a human login and far
# below a scripted attempt.
#
# The flow executor is served at /if/flow/<slug>/, not /flows/: the latter is
# the API-ish prefix this rule used to match and answers 404, so the rule was
# throttling nothing on the login path. Verified against the live instance.
resource "cloudflare_ruleset" "authentik_rate_limit" {
  zone_id = cloudflare_zone.cowlab.id
  name    = "authentik login rate limit"
  kind    = "zone"
  phase   = "http_ratelimit"

  rules = [{
    action      = "block"
    description = "Throttle Authentik login and OAuth entry points per source IP"
    enabled     = true
    expression  = "(http.host eq \"auth.cowlab.org\" and (starts_with(http.request.uri.path, \"/source/oauth/\") or starts_with(http.request.uri.path, \"/if/flow/\")))"
    ratelimit = {
      characteristics     = ["cf.colo.id", "ip.src"]
      period              = 10
      requests_per_period = 10
      mitigation_timeout  = 10
    }
  }]
}

# Challenge the admin interface and the open enrollment flow at the edge. Browsers
# solve a managed challenge invisibly; the login flow and the API are untouched, so
# this does not affect SSO or the Terraform provider's own /api/v3 calls.
#
# Both rules live in ONE ruleset because this plan allows a single custom ruleset
# per zone and phase. A second resource with kind = "zone" and phase =
# "http_request_firewall_custom" is rejected by the API with
#
#   20217: 'zone' is not a valid value for kind because exceeded maximum number
#          of zone rulesets for phase http_request_firewall_custom
#
# which is what #102 hit. Growing the firewall means adding a rule to this list,
# never adding another resource with the same kind and phase.
#
# The enrollment rule is scoped to the enrollment flow, so existing users signing
# in through /if/flow/default-authentication-flow/ are untouched. The OAuth
# callback path is also untouched: the challenge runs once, after Google redirects
# back, and the cf_clearance cookie carries the rest of the flow.
#
# Authentik's native CAPTCHA stage is the stronger control, but it needs a
# Cloudflare Turnstile widget and keys provisioned through Vaultwarden; this is the
# interim control until those exist.
#
# `moved` keeps the existing ruleset object when the resource is renamed from its
# admin-only name. Deleting and recreating it is not possible while it is the
# zone's only ruleset in this phase.
moved {
  from = cloudflare_ruleset.authentik_admin_challenge
  to   = cloudflare_ruleset.authentik_edge_challenges
}

resource "cloudflare_ruleset" "authentik_edge_challenges" {
  zone_id = cloudflare_zone.cowlab.id
  name    = "authentik edge challenges"
  kind    = "zone"
  phase   = "http_request_firewall_custom"

  rules = [
    {
      action      = "managed_challenge"
      description = "Challenge the Authentik admin interface; login flows and API stay exempt"
      enabled     = true
      expression  = "(http.host eq \"auth.cowlab.org\" and starts_with(http.request.uri.path, \"/if/admin\"))"
    },
    {
      action      = "managed_challenge"
      description = "Challenge the open enrollment flow"
      enabled     = true
      expression  = "(http.host eq \"auth.cowlab.org\" and starts_with(http.request.uri.path, \"/if/flow/default-source-enrollment\"))"
    },
  ]
}
