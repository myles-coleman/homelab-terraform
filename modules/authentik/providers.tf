resource "authentik_provider_proxy" "apps" {
  for_each = var.applications

  name               = each.value.name
  external_host      = each.value.external_host
  authorization_flow = data.authentik_flow.authorization.id
  invalidation_flow  = data.authentik_flow.invalidation.id
  mode               = each.value.mode

  # The outpost forwards to the app over the in-cluster Traefik Service, and
  # every backend behind it speaks plain HTTP, so origin certificate validation
  # never applies. Leaving this at the provider default (true) makes the outpost
  # reject the internal hop for no security benefit.
  internal_host_ssl_validation = false

  # Eight hours: long enough that media sessions are not interrupted, short
  # enough that a removed user loses access the same day.
  access_token_validity = "hours=8"

  # Only set when the application declares `basic_auth`. Leaving these null for
  # every other application means the provider applies its own defaults and their
  # resources plan no changes; the outpost then returns the credential on the auth
  # response, and the namespace-local Traefik middleware copies `authorization`
  # onto the upstream request. The values come from the allowed group's
  # attributes, which this unit does not manage.
  basic_auth_enabled            = try(each.value.basic_auth.enabled, null)
  basic_auth_username_attribute = try(each.value.basic_auth.username_attribute, null)
  basic_auth_password_attribute = try(each.value.basic_auth.password_attribute, null)
}
