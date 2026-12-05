include "root" {
  path = find_in_parent_folders("root.hcl")
}

locals {
  common_inputs = yamldecode(file(find_in_parent_folders("common-inputs.yaml")))
}

inputs = {
  authentik_url = local.common_inputs.authentik_url
  domain        = local.common_inputs.domain

  groups = {
    homelab = {
      name = "homelab"
    }
  }

  # Exists in the Authentik UI, not here, because its `attributes` carry the
  # sandbox's HTTP Basic credential. Declaring it under `groups` would write that
  # password into this unit's state, so it is read by name instead and only used
  # to bind the application.
  existing_groups = {
    sandbox-users = "sandbox-users"
  }

  # Each application is reachable by the groups listed here. `any_authenticated`
  # is still supported for an app that must be reachable by every enrolled
  # account, but no application uses it now: the launcher is gated like the rest.
  # Adding an app does not expose it: the Traefik HTTPRoute must also carry the
  # shared `authentik` forward-auth Middleware and a ReferenceGrant must name that
  # route's namespace. For remote access it also needs a proxied DNS record; the
  # tunnel is a single wildcard rule, so the record is the whole change there.
  #
  # Enrollment is open on purpose: the Google source accepts any account, and the
  # user list in Authentik is where a new enrollment is seen before anyone
  # decides whether it joins `homelab`. The enrollment blueprint must therefore
  # keep `create_users_group` unset — auto-adding enrollees to `homelab` would
  # turn open signup into access to every gated application. A new account that
  # has not been assigned a group reaches nothing, including the launcher.
  #
  # The map keys are resource addresses, not names: `jellyseerr` and `openwebui`
  # are kept as keys because changing a key destroys and recreates the provider,
  # the application and its policy bindings - a window in which nothing gated can
  # authenticate - for a cosmetic gain. `name` and `external_host` are what users
  # actually see.
  #
  # Seerr keeps its own login behind the gate: no stable release supports OIDC or
  # forward-auth, so the gate is a perimeter control, not single sign-on.
  applications = {
    jellyseerr = {
      name          = "Seerr"
      slug          = "jellyseerr"
      external_host = "https://seerr.${local.common_inputs.domain}"
      groups        = ["homelab"]
    }
    openwebui = {
      name          = "Open WebUI"
      slug          = "openwebui"
      external_host = "https://chat.${local.common_inputs.domain}"
      groups        = ["homelab"]
    }
    copyparty = {
      name          = "Copyparty"
      slug          = "copyparty"
      external_host = "https://copyparty.${local.common_inputs.domain}"
      groups        = ["homelab"]
    }
    # The second Homepage instance — the landing page at the end of the
    # enrollment funnel — behind the same `homelab` gate as every other app.
    #
    # It was briefly open to any enrolled account so a new signup had somewhere
    # to land. That made enrollment look like access: an unapproved stranger got
    # four tiles that all failed on click. Gating it means enrollment creates an
    # account and nothing else; the 403 page is what an unapproved user sees, and
    # the fix is the operator adding them to the group, not a second login.
    #
    # `home` is a resource address, not a display name: renaming the key destroys
    # and recreates this provider, the application and its policy binding, which
    # is a window in which nothing on the host can authenticate.
    home = {
      name          = "Home"
      slug          = "home"
      external_host = "https://home.${local.common_inputs.domain}"
      groups        = ["homelab"]
    }
    # Longhorn has no authentication of its own. The gate is the only login in
    # front of a UI that can delete volumes, so it is deliberately in the same
    # group as the rest of the homelab rather than being left unauthenticated on
    # the LAN.
    longhorn = {
      name          = "Longhorn"
      slug          = "longhorn"
      external_host = "https://longhorn.${local.common_inputs.domain}"
      groups        = ["homelab"]
    }
    sandbox = {
      name          = "Sandbox"
      slug          = "sandbox"
      external_host = "https://sandbox.${local.common_inputs.domain}"
      groups        = ["sandbox-users"]

      # OpenCode keeps its own HTTP Basic authentication, so the outpost has to
      # satisfy it: the credential comes from the group's app_username /
      # app_password attributes and is forwarded by the namespace-local Traefik
      # middleware's `authorization` auth-response header.
      basic_auth = {
        enabled = true
      }
    }
  }
}

generate "provider" {
  path      = "_provider.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<EOF
provider "authentik" {
  url = "${local.common_inputs.authentik_url}"
  # A variable reference, not an interpolation: the token is resolved by
  # OpenTofu from TF_VAR_authentik_token at run time, so no credential is ever
  # written into this generated file or into Terraform state. The provider
  # marks `token` as required and does not fall back to an environment variable
  # itself, which is why the reference has to be here.
  token = var.authentik_token
}
EOF
}
