# DNS records for cowlab.org.
#
# Three shapes, and the shape decides whether a record is needed at all:
#
#   * in-cluster, LAN only   -> nothing here. The *.cowlab.org wildcard below
#                               already points at the load balancer, and Traefik
#                               routes the hostname.
#   * in-cluster, remote     -> a proxied CNAME to the tunnel, so Cloudflare
#                               carries the traffic and cloudflared dials Traefik.
#                               The tunnel itself has one wildcard ingress rule
#                               (see tunnel.tf), so this record is the only
#                               per-host thing left.
#   * outside the cluster    -> a plain A record to var.homelab_ip.
resource "cloudflare_dns_record" "npm" {
  zone_id = cloudflare_zone.cowlab.id
  name    = "npm.cowlab.org"
  type    = "A"
  content = var.homelab_ip
  ttl     = 1
}

resource "cloudflare_dns_record" "pihole" {
  zone_id = cloudflare_zone.cowlab.id
  name    = "pihole.cowlab.org"
  type    = "A"
  content = var.homelab_ip
  ttl     = 1
}

resource "cloudflare_dns_record" "pikvm" {
  zone_id = cloudflare_zone.cowlab.id
  name    = "pikvm.cowlab.org"
  type    = "A"
  content = var.homelab_ip
  ttl     = 1
}

resource "cloudflare_dns_record" "vaultwarden" {
  zone_id = cloudflare_zone.cowlab.id
  name    = "vaultwarden.cowlab.org"
  type    = "A"
  content = var.homelab_ip
  ttl     = 1
}

resource "cloudflare_dns_record" "lb_wildcard" {
  zone_id = cloudflare_zone.cowlab.id
  name    = "*.cowlab.org"
  type    = "A"
  content = var.lb_ip
  ttl     = 1
}

# The public homepage, privacy policy, and terms (homelab-cluster/manifests/cluster/website).
#
# This is the host Google's OAuth brand review fetches, so it is the one
# published host that is deliberately not behind Authentik. `www` is used
# everywhere in the OAuth console because the apex is not covered by the
# wildcard record, the tunnel's `*.cowlab.org` ingress rule, or the wildcard
# certificate -- serving the apex would need three changes, none of which buy
# anything.
#
# The tunnel needs no matching rule: the wildcard ingress already carries it.
resource "cloudflare_dns_record" "tunnel_www" {
  zone_id = cloudflare_zone.cowlab.id
  name    = "www.${var.domain}"
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.homelab.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1
}

# Search Console domain verification for cowlab.org, which Google requires before
# it will review the OAuth app's branding.
#
# Created only when the token is set: `GOOGLE_SITE_VERIFICATION` is a repository
# variable holding the full `google-site-verification=...` string that Search
# Console displays. The value is public -- it is served in DNS -- so it is not a
# secret.
#
# The content is the raw string, NOT a quoted one. Cloudflare stores exactly what
# it is given and adds the presentation quotes itself, so wrapping it here made the
# served value `"\"google-site-verification=...\""` -- a TXT string whose first and
# last characters are literal quote marks, which Search Console does not match.
resource "cloudflare_dns_record" "google_site_verification" {
  count = var.google_site_verification == "" ? 0 : 1

  zone_id = cloudflare_zone.cowlab.id
  name    = var.domain
  type    = "TXT"
  content = var.google_site_verification
  ttl     = 1
}

# Tunnel hostnames.
#
# These are explicit CNAMEs to the tunnel, so they override the *.cowlab.org
# wildcard A record that points at the LAN address. proxied must stay true: the
# tunnel only receives traffic for proxied records, and an unproxied CNAME would
# point browsers at cfargotunnel.com directly.
#
# A record here no longer needs a matching rule in tunnel.tf: that file holds one
# wildcard ingress rule, so the record is the whole per-host change. This is the
# layer external-dns will own next; until it does, adding a remotely reachable
# service means adding one of these blocks.

# Transition alias: kept so that bookmarks to the pre-rename hostname still work
# remotely, where the cluster's 301 can only be reached through the tunnel.
# Delete alongside the matching `httproute-legacy-host.yaml` in the cluster repo.
resource "cloudflare_dns_record" "tunnel_jellyseerr" {
  zone_id = cloudflare_zone.cowlab.id
  name    = "jellyseerr.${var.domain}"
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.homelab.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1
}

# `authentik.cowlab.org` had a record here until the rename to auth.cowlab.org
# was finished. It was withdrawn only after the route stopped serving it and the
# Google redirect URI for it was removed, so nothing pointed at a dead host on the
# way out. Removing the record is what unpublishes the name; the *.cowlab.org
# wildcard still resolves it inside the LAN, where Traefik now answers 404.
resource "cloudflare_dns_record" "tunnel_seerr" {
  zone_id = cloudflare_zone.cowlab.id
  name    = "seerr.${var.domain}"
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.homelab.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1
}

# Transition alias: see tunnel_jellyseerr.
resource "cloudflare_dns_record" "tunnel_openwebui" {
  zone_id = cloudflare_zone.cowlab.id
  name    = "openwebui.${var.domain}"
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.homelab.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1
}

# chat.cowlab.org used to be an A record to var.homelab_ip, where Nginx Proxy
# Manager answered with its "Default Site" and had no certificate for the name
# (hence `tlsv1 unrecognized name` on 443). It now belongs to the cluster's chat
# UI, so it becomes a tunnel hostname like the rest.
resource "cloudflare_dns_record" "tunnel_chat" {
  zone_id = cloudflare_zone.cowlab.id
  name    = "chat.${var.domain}"
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.homelab.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1
}

# The identity provider has to be reachable remotely: a remote browser is sent
# here by the forward-auth outpost before it can reach any gated application.
resource "cloudflare_dns_record" "tunnel_auth" {
  zone_id = cloudflare_zone.cowlab.id
  name    = "auth.${var.domain}"
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.homelab.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1
}

resource "cloudflare_dns_record" "tunnel_copyparty" {
  zone_id = cloudflare_zone.cowlab.id
  name    = "copyparty.${var.domain}"
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.homelab.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1
}

# Jellyfin runs off-cluster on the homelab host but is published through the
# cluster's external-proxy and Authentik forward-auth gate, so the tunnel's
# wildcard rule carries it to Traefik like any other remote host. No Cloudflare
# Access application sits in front of it.
resource "cloudflare_dns_record" "tunnel_jellyfin" {
  zone_id = cloudflare_zone.cowlab.id
  name    = "jellyfin.${var.domain}"
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.homelab.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1
}

# The gated household launcher (homelab-cluster spec 12).
#
# The record is the whole per-host change: tunnel.tf carries one wildcard ingress
# rule, so no rule is added here. The host is protected by the cluster's
# Authentik forward-auth gate.
resource "cloudflare_dns_record" "tunnel_home" {
  zone_id = cloudflare_zone.cowlab.id
  name    = "home.${var.domain}"
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.homelab.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1
}

# The Mexico trip itinerary (homelab-cluster spec 15). Proxied tunnel CNAME so
# the Authentik-gated app is reachable remotely; the tunnel's wildcard ingress
# rule needs no per-host change.
resource "cloudflare_dns_record" "tunnel_mexico" {
  zone_id = cloudflare_zone.cowlab.id
  name    = "mexico.${var.domain}"
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.homelab.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1
}

# ArgoCD GitHub push webhooks. A dedicated hostname so only POST /api/webhook is
# published (homelab-cluster HTTPRoute argocd-webhook) and the main ArgoCD UI
# stays LAN-only; ArgoCD verifies GitHub's HMAC signature with the shared secret
# in argocd-secret, so this host intentionally has no Authentik gate.
resource "cloudflare_dns_record" "tunnel_argocd_webhook" {
  zone_id = cloudflare_zone.cowlab.id
  name    = "argocd-webhook.${var.domain}"
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.homelab.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1
}
