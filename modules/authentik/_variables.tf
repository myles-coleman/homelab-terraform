variable "authentik_url" {
  description = "Base URL of the Authentik instance."
  type        = string
}

variable "authentik_token" {
  description = "Authentik API token. Supplied at run time from TF_VAR_authentik_token, which CI maps from the AUTHENTIK_TOKEN secret. Never set it in a file."
  type        = string
  sensitive   = true

  # Defaulted to empty so `tofu validate` passes in the credential-free validate
  # job: the provider marks `token` as required, so it must appear in the
  # provider block, but validation must not need a real value. A plan or apply
  # that reaches the API without this set fails on authentication, which is the
  # loud failure we want.
  default = ""
}

variable "domain" {
  description = "Base domain for application hosts, e.g. cowlab.org."
  type        = string
}

variable "groups" {
  description = "Groups to create, keyed by the name applications use to reference them."
  type = map(object({
    name         = string
    is_superuser = optional(bool, false)
  }))
  default = {}
}

variable "existing_groups" {
  description = "Groups that already exist in Authentik and are not managed here, keyed by the name applications use to reference them. Use this for groups whose attributes hold a secret (such as HTTP-Basic credentials), so the value never enters Terraform state."

  type    = map(string)
  default = {}

  validation {
    condition     = alltrue([for key, name in var.existing_groups : name != "" && !contains(keys(var.groups), key)])
    error_message = "Each existing_groups value must be a non-empty Authentik group name, and its key must not also appear in var.groups: that would create the group in this unit and look it up at the same time."
  }
}

variable "applications" {
  description = "Applications to publish through the forward-auth outpost. An application is reachable by members of the groups listed in groups[], or by any authenticated user when any_authenticated = true. An empty groups list with any_authenticated unset means nobody can use it, which is the safe default."

  type = map(object({
    name          = string
    slug          = string
    external_host = string
    mode          = optional(string, "forward_single")
    groups        = optional(list(string), [])

    # Admit every user who completed enrollment, not just a group. This is for
    # the public launcher only: it is the landing page of the enrollment funnel,
    # while `homelab` remains the allowlist for the applications that matter.
    # Mutually exclusive with `groups`, which would be redundant.
    any_authenticated = optional(bool, false)

    # Set this when the application keeps its own HTTP Basic authentication and
    # the outpost must satisfy it. The credential lives on the allowed group's
    # attributes, not here, so nothing secret reaches Terraform state.
    basic_auth = optional(object({
      enabled            = optional(bool, true)
      username_attribute = optional(string, "app_username")
      password_attribute = optional(string, "app_password")
    }))
  }))
  default = {}

  validation {
    condition = alltrue([
      for app in var.applications :
      !(app.any_authenticated && length(app.groups) > 0)
    ])
    error_message = "An application must set either groups or any_authenticated, not both. any_authenticated already admits every enrolled user, so a group list adds nobody."
  }

  validation {
    condition = alltrue([
      for app in var.applications :
      contains(["proxy", "forward_single", "forward_domain"], app.mode)
    ])
    error_message = "Each application's mode must be one of: proxy, forward_single, forward_domain."
  }

  validation {
    condition = alltrue([
      for app in var.applications :
      startswith(app.external_host, "https://")
    ])
    error_message = "Each application's external_host must start with https:// — the forward-auth cookie is issued on that origin and Traefik only serves websecure."
  }
}

variable "oauth2_applications" {
  description = "Applications to publish as OAuth2/OpenID Connect providers. Each is bound to the groups listed in groups[]; an empty groups list admits nobody."

  type = map(object({
    name          = string
    slug          = string
    client_id     = string
    redirect_uris = list(string)
    logout_uri    = optional(string, "")
    groups        = optional(list(string), [])
    meta_hide     = optional(bool, false)
  }))
  default = {}

  validation {
    condition = alltrue([
      for app in var.oauth2_applications :
      length(app.redirect_uris) > 0 && alltrue([for uri in app.redirect_uris : startswith(uri, "https://")])
    ])
    error_message = "Each OAuth2 application must declare at least one redirect URI, and every redirect URI must start with https://."
  }

  validation {
    condition = alltrue([
      for app in var.oauth2_applications :
      app.logout_uri == "" || startswith(app.logout_uri, "https://")
    ])
    error_message = "An OAuth2 application logout_uri, when set, must start with https://."
  }
}

variable "outpost_name" {
  description = "Name of the proxy outpost the Traefik forwardAuth middleware authenticates against."
  type        = string
  default     = "traefik-forward-auth"
}

variable "discord_webhook_url" {
  description = "Discord webhook URL for enrollment notifications. A credential: anyone holding it can post to that channel. Supplied from the DISCORD_WEBHOOK_URL secret, and recorded in Terraform state the same way the Cloudflare tunnel secret and the Google OAuth client secret already are."
  type        = string
  sensitive   = true

  validation {
    condition     = startswith(var.discord_webhook_url, "https://discord.com/api/webhooks/")
    error_message = "discord_webhook_url must be a Discord webhook URL (https://discord.com/api/webhooks/...). An empty value means nobody is notified when a user enrolls, so it is rejected rather than silently disabled."
  }
}
