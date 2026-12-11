# Email Routing for privacy@cowlab.org.
#
# The privacy policy and terms promise a contact address that is read. There is no
# mail service on the domain, and a self-hosted one is a poor trade here: SMTP
# cannot go through the Cloudflare Tunnel (port 25 is not proxied), and running
# inbound mail on a home connection costs deliverability, backups and abuse
# handling for one address that only needs to receive.
#
# Cloudflare Email Routing is forwarding-only: Cloudflare becomes the MX, accepts
# mail for the zone, and forwards a matching local part to a verified inbox. No
# mailbox, no IMAP, no sending. The policy promises a working contact, not a
# specific sender, so replies leaving from the destination inbox are acceptable;
# if replies must carry the domain, add a sending identity to that inbox.
#
# This file is phase 1 of two, because Cloudflare rejects a forward rule whose
# destination is not yet verified and this repository applies on merge:
#
#   1. Apply this file. It enables Email Routing for the zone (which adds and
#      locks the MX and SPF records) and creates the destination address, which
#      makes Cloudflare email a verification link to that inbox.
#   2. Click the link, then apply `email-rule.tf`. Until then, mail to the domain
#      has no rule to match and is rejected, which is the same state as before.
#
# The MX and SPF records are owned by Email Routing once enabled; do not declare
# them as `cloudflare_dns_record` resources or the two will fight. The
# `google-site-verification` TXT record at the apex is a separate name and is
# unaffected.
resource "cloudflare_email_routing_dns" "cowlab" {
  zone_id = cloudflare_zone.cowlab.id
  # `name` is deliberately omitted. It is optional and means "the subdomain to
  # enable routing on"; for the zone apex, sending the zone name is rejected with
  # 422 "Invalid Input: must be a subdomains of cowlab.org". Leaving it unset lets
  # the API use the apex, which is what this zone needs.
}

# Account-level, reusable across zones, and verified once. The verification link
# is sent by Cloudflare on create; it cannot be completed by Terraform, which is
# why the rule that depends on it lands in a second apply.
resource "cloudflare_email_routing_address" "privacy_forward" {
  account_id = var.cloudflare_account_id
  email      = var.email_routing_forward_to
}
