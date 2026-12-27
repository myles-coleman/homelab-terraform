resource "authentik_application" "apps" {
  for_each = var.applications

  name               = each.value.name
  slug               = each.value.slug
  protocol_provider  = authentik_provider_proxy.apps[each.key].id
  policy_engine_mode = "any"
  meta_publisher     = "homelab"

  # Deliberately no `group`: that field puts every user of a group into the app
  # launcher regardless of policy. Authorization is expressed as policy bindings
  # in policies.tf instead, so an application is reachable only by the groups
  # named in its `groups` list, or by any enrolled user when `any_authenticated`
  # is set.
}

# OAuth2/OIDC applications are separate from the forward-auth proxy
# applications: a backend can have a proxy provider for the Traefik gate and an
# OAuth2 provider for its own SSO login, but an Authentik application points at
# one protocol provider.
resource "authentik_application" "oauth2_apps" {
  for_each = var.oauth2_applications

  name               = each.value.name
  slug               = each.value.slug
  protocol_provider  = authentik_provider_oauth2.oauth2_apps[each.key].id
  policy_engine_mode = "any"
  meta_publisher     = "homelab"
  meta_hide          = each.value.meta_hide

  # Authorization is expressed as policy bindings in policies.tf, same as the
  # proxy applications: no `group` field, so the app is not auto-published.
}
