# Random secret for tunnel authentication
resource "random_password" "tunnel_secret" {
  length = 64
}

# Cloudflare Tunnel for exposing services to the internet
resource "cloudflare_zero_trust_tunnel_cloudflared" "homelab" {
  account_id    = var.cloudflare_account_id
  name          = "homelab-tunnel"
  config_src    = "cloudflare"
  tunnel_secret = base64sha256(random_password.tunnel_secret.result)
}

# Tunnel configuration - routes traffic to Traefik
resource "cloudflare_zero_trust_tunnel_cloudflared_config" "homelab" {
  account_id = var.cloudflare_account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.homelab.id

  config = {
    # Origin is the Gateway's websecure listener, not plain HTTP: the web
    # entrypoint redirects to https, so a tunnel pointed at :80 would return a
    # 301 to the browser, which would come straight back through the tunnel and
    # loop.
    ingress = [
      {
        # One rule for every hostname, including off-cluster backends: they are
        # listed in the cluster's external-proxy and gated by Authentik
        # forward-auth like any in-cluster app.
        #
        # Previously each remotely reachable host had its own ingress rule and
        # its own origin_server_name, so publishing a service meant editing this
        # file, adding a DNS record, and keeping the two in step. match_sn_ito_host
        # replaces the per-host origin_server_name: cloudflared presents the
        # request's Host as SNI, which the Gateway's *.cowlab.org certificate
        # covers. Adding a host is now a proxied CNAME (records.tf) plus an
        # HTTPRoute in the cluster repo — and once external-dns owns the records,
        # only the HTTPRoute.
        #
        # `match_sn_ito_host` is spelled that way in the provider schema
        # (cloudflare/cloudflare 5.18.0, zero_trust_tunnel_cloudflared_config);
        # it maps to Cloudflare's matchSNItoHost. Do not "fix" it.
        hostname = "*.cowlab.org"
        service  = "https://traefik.traefik.svc.cluster.local:443"
        origin_request = {
          match_sn_ito_host = true
        }
      },
      {
        # Catch-all rule (required) - returns 404 for unmatched requests
        service = "http_status:404"
      }
    ]
    warp_routing = {
      enabled = false
    }
  }
}

# Data source to get the tunnel token for use in Kubernetes
data "cloudflare_zero_trust_tunnel_cloudflared_token" "homelab" {
  account_id = var.cloudflare_account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.homelab.id
}
