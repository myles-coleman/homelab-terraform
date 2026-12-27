output "outpost_id" {
  description = "ID of the proxy outpost. The Traefik forwardAuth middleware reaches it at authentik-outpost.authentik.svc.cluster.local:9000."
  value       = authentik_outpost.traefik.id
}

output "outpost_name" {
  description = "Name of the proxy outpost, as shown in the Authentik UI."
  value       = authentik_outpost.traefik.name
}

output "group_ids" {
  description = "Map of declared group key to Authentik group ID."
  value       = { for key, group in authentik_group.this : key => group.id }
}

output "applications" {
  description = "Map of application key to its slug and policy-provider binding."
  value = {
    for key, app in authentik_application.apps : key => {
      id                = app.id
      uuid              = app.uuid
      slug              = app.slug
      provider_id       = authentik_provider_proxy.apps[key].id
      authorized_groups = var.applications[key].groups
    }
  }
}

output "games_panel_authentik_credentials" {
  description = "Sensitive forward-auth JWT verification values for the games-panel ExternalSecret. Read with `tofu output -json` by the operator and store in Vaultwarden; never commit the values."
  value = {
    client_id     = authentik_provider_proxy.apps["games"].client_id
    client_secret = authentik_provider_proxy.apps["games"].client_secret
    issuer        = "${var.authentik_url}/application/o/games/"
  }
  sensitive = true
}

output "oauth2_applications" {
  description = "Map of OAuth2 application key to its slug, client id, and policy-provider binding."
  value = {
    for key, app in authentik_application.oauth2_apps : key => {
      id                = app.id
      uuid              = app.uuid
      slug              = app.slug
      client_id         = authentik_provider_oauth2.oauth2_apps[key].client_id
      provider_id       = authentik_provider_oauth2.oauth2_apps[key].id
      authorized_groups = var.oauth2_applications[key].groups
    }
  }
}
