# OAuth2/OpenID Connect providers for applications that authenticate users
# themselves (for example the Jellyfin SSO plugin). The proxy outpost does not
# use these providers; they are separate applications in Authentik.
#
# `fetch_certificate` and `fetch_key` are false: the certificate is only needed
# as an ID for the provider's signing key, and the private key must never be
# pulled into Terraform state through a data source.
data "authentik_certificate_key_pair" "self_signed" {
  name              = "authentik Self-signed Certificate"
  fetch_certificate = false
  fetch_key         = false
}

# The three standard scopes. Authentik's default profile mapping includes the
# `groups` claim the Jellyfin plugin reads for role mapping.
data "authentik_property_mapping_provider_scope" "oauth2_defaults" {
  managed_list = [
    "goauthentik.io/providers/oauth2/scope-email",
    "goauthentik.io/providers/oauth2/scope-openid",
    "goauthentik.io/providers/oauth2/scope-profile",
  ]
}

resource "authentik_provider_oauth2" "oauth2_apps" {
  for_each = var.oauth2_applications

  name      = each.value.name
  client_id = each.value.client_id

  # Public client with PKCE: the plugin is a native/server client that cannot
  # keep a secret out of the Jellyfin config on older versions, and PKCE
  # binds the authorization code to the verifier. No client secret is handed to
  # the backend.
  client_type = "public"

  # Authentik 2026.5.6 creates the provider with an empty grant_types list
  # unless it is set explicitly, and then rejects authorize with
  # "Invalid grant_type for provider". The Jellyfin plugin uses the
  # authorization-code flow with PKCE and does not request refresh tokens.
  grant_types = ["authorization_code"]

  authentication_flow = data.authentik_flow.authentication.id
  authorization_flow  = data.authentik_flow.authorization.id
  invalidation_flow   = data.authentik_flow.invalidation.id
  signing_key         = data.authentik_certificate_key_pair.self_signed.id

  allowed_redirect_uris = [
    for uri in each.value.redirect_uris : {
      matching_mode = "strict"
      url           = uri
    }
  ]

  logout_method = "backchannel"
  logout_uri    = each.value.logout_uri == "" ? null : each.value.logout_uri

  # The Jellyfin plugin reads the groups claim from the ID token first.
  include_claims_in_id_token = true
  sub_mode                   = "hashed_user_id"
  property_mappings          = data.authentik_property_mapping_provider_scope.oauth2_defaults.ids
}
