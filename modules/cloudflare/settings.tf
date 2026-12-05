# Force HTTPS at the edge for every host in the zone.
#
# Traefik already redirects plaintext to HTTPS, but that redirect only runs after
# the request has reached the origin. When Cloudflare proxies a request to the
# tunnel, the client's scheme is not preserved: an `http://www.cowlab.org/` request
# is fetched from Traefik over HTTPS and answered `200`, so the browser never
# learns to switch. This setting makes Cloudflare answer the plaintext request
# itself with a redirect, before the tunnel is involved, which also covers hosts
# served by something other than the cluster.
#
# `always_use_https` is a zone-level setting, not a DNS record, and it is the only
# place the redirect is enforced for proxied names. The HSTS header on the website
# is a separate, origin-side control and does not replace this.
resource "cloudflare_zone_setting" "always_use_https" {
  zone_id    = cloudflare_zone.cowlab.id
  setting_id = "always_use_https"
  value      = "on"
}
