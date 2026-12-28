include "root" {
  path = find_in_parent_folders("root.hcl")
}

locals {
  common_inputs = yamldecode(file(find_in_parent_folders("common-inputs.yaml")))
}

inputs = {
  authentik_url = local.common_inputs.authentik_url
  domain        = local.common_inputs.domain

  # A credential (anyone with it can post to the channel), supplied by the
  # DISCORD_WEBHOOK_URL secret. Required, so an unset secret fails the plan
  # instead of silently dropping the enrollment notification.
  discord_webhook_url = get_env("DISCORD_WEBHOOK_URL")

  groups = {
    homelab = {
      name = "homelab"
    }
    # Jellyfin administrators. Empty by default; assign members in the
    # Authentik UI. The Jellyfin plugin maps this group to its admin role,
    # while `homelab` maps to a non-admin playback role.
    jellyfin-admins = {
      name = "jellyfin-admins"
    }
    # Dedicated least-privilege group for the game panel; membership is assigned
    # in the Authentik UI so it stays separate from the household `homelab` group.
    games-admins = {
      name = "games-admins"
    }
    # Fixed companions group for the Mexico trip itinerary (spec 15). Membership
    # is assigned in the Authentik UI; recreating this Terraform group loses
    # UI-added members.
    mexico-trip = {
      name = "mexico-trip"
    }
  }

  # Exists in the Authentik UI, not here, because its `attributes` carry the
  # sandbox's HTTP Basic credential. Declaring it under `groups` would write that
  # password into this unit's state, so it is read by name instead and only used
  # to bind the application.
  existing_groups = {
    sandbox-users = "sandbox-users"
  }

  # Each application is reachable by the groups listed here, or by any
  # authenticated user when `any_authenticated = true` (only the launcher does
  # that). Adding an app does not expose it: the Traefik HTTPRoute must also carry
  # the shared `authentik` forward-auth Middleware and a ReferenceGrant must name
  # that route's namespace. For remote access it also needs a proxied DNS record;
  # the tunnel is a single wildcard rule, so the record is the whole change there.
  #
  # Enrollment is open on purpose: the Google source accepts any account, and the
  # user list in Authentik is where a new enrollment is seen before anyone
  # decides whether it joins `homelab`. The enrollment blueprint must therefore
  # keep `create_users_group` unset — auto-adding enrollees to `homelab` would
  # turn open signup into access to every gated application.
  #
  # The map keys are resource addresses, not names: `jellyseerr` and `openwebui`
  # are kept as keys because changing a key destroys and recreates the provider,
  # the application and its policy bindings - a window in which nothing gated can
  # authenticate - for a cosmetic gain. `name` and `external_host` are what users
  # actually see.
  #
  # Seerr keeps its own login behind the gate: no stable Seerr release supports
  # OIDC or forward-auth, so the gate is a perimeter control, not single
  # sign-on. Jellyfin has its own OIDC provider below for the aussierk plugin.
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
    # Jellyfin runs off-cluster on the homelab host and is fronted by the
    # external-proxy; this provider is the perimeter gate for its browser and
    # API traffic. Its own login uses the separate OAuth2 provider below.
    jellyfin = {
      name          = "Jellyfin"
      slug          = "jellyfin"
      external_host = "https://jellyfin.${local.common_inputs.domain}"
      groups        = ["homelab"]
    }
    # The second Homepage instance — the landing page at the end of the
    # enrollment funnel. `any_authenticated` means every enrolled account can
    # open it, which is the point: a new signup gets somewhere to land, and the
    # first request to any other app is still checked against `homelab`.
    #
    # The page is safe to show to any account (four plain links, no widget or
    # data path), and the tiles' target hosts keep their own gates. Do not add
    # `homelab` back here: a group binding alongside `any_authenticated` is
    # redundant and the module rejects it.
    #
    # `home` is a resource address, not a display name: renaming the key destroys
    # and recreates this provider, the application and its policy binding, which
    # is a window in which nothing on the host can authenticate.
    home = {
      name              = "Home"
      slug              = "home"
      external_host     = "https://home.${local.common_inputs.domain}"
      any_authenticated = true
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
    # The QIDI Q2's Fluidd UI (off-cluster, behind the external-proxy in
    # homelab-cluster). The printer can move axes, heat the nozzle/chamber and
    # start prints, so it belongs behind the same `homelab` gate as Longhorn
    # rather than being reachable by any LAN/tailnet client.
    printer = {
      name          = "QIDI Q2"
      slug          = "printer"
      external_host = "https://printer.${local.common_inputs.domain}"
      groups        = ["homelab"]
    }
    # Admin-only game panel (spec 14). It exposes controls to start/stop games
    # and the shared EC2 proxy, so authorization is the dedicated games-admins
    # group rather than the broader homelab group. No Cloudflare tunnel record is
    # added; the host stays on the LAN/tailnet wildcard.
    games = {
      name          = "Game Panel"
      slug          = "games"
      external_host = "https://games.${local.common_inputs.domain}"
      groups        = ["games-admins"]
    }
    # Mexico trip collaborative itinerary (spec 15). Bound only to the fixed
    # mexico-trip group; no any_authenticated or open enrollment.
    mexico = {
      name          = "Mexico Trip"
      slug          = "mexico"
      external_host = "https://mexico.${local.common_inputs.domain}"
      groups        = ["mexico-trip"]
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

  # OAuth2/OpenID Connect applications for backends with their own SSO support.
  # Jellyfin uses the aussierk SSO plugin (public client + PKCE); its callback
  # is `https://jellyfin.cowlab.org/sso/OIDC/Callback/authentik`. The app is
  # bound to `homelab`, same as the forward-auth gate, and hidden from the
  # Authentik launcher because users start at Jellyfin's login page.
  oauth2_applications = {
    jellyfin = {
      name          = "Jellyfin SSO"
      slug          = "jellyfin-sso"
      client_id     = "jellyfin-sso"
      redirect_uris = ["https://jellyfin.${local.common_inputs.domain}/sso/OIDC/Callback/authentik"]
      logout_uri    = "https://jellyfin.${local.common_inputs.domain}/sso/OIDC/BackchannelLogout/authentik"
      groups        = ["homelab"]
      meta_hide     = true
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
