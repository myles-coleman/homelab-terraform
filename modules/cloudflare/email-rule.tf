# Phase 2 of Email Routing: the rule that actually forwards privacy@cowlab.org.
#
# Kept out of `email.tf` because Cloudflare rejects a forward rule whose
# destination address is not yet verified, and this repository applies on merge.
# A single apply would fail on `main` in the window between creating the address
# (which sends the verification link) and someone clicking it. Apply `email.tf`
# first, verify the destination, then apply this file.
#
# The destination is the address, not the destination-address id: that is the
# shape the Cloudflare API documents for a `forward` action and the shape the
# provider's examples use. If a future API change starts returning the id, the
# read-back will show a diff here rather than a silent no-op.
#
# Nothing matches mail for the domain until this rule exists, so a merge order
# mistake rejects mail rather than forwarding it somewhere unintended.
resource "cloudflare_email_routing_rule" "privacy" {
  zone_id = cloudflare_zone.cowlab.id
  name    = "privacy@${var.domain} to ${var.email_routing_forward_to}"
  enabled = true

  matchers = [
    {
      type  = "literal"
      field = "to"
      value = "privacy@${var.domain}"
    },
  ]

  actions = [
    {
      type  = "forward"
      value = [var.email_routing_forward_to]
    },
  ]
}
