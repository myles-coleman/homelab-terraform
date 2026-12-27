variable "cloudflare_account_id" {
  description = "Cloudflare account ID"
  type        = string
}

variable "cloudflare_zone_id" {
  description = "Cloudflare zone ID for importing existing zone"
  type        = string
}

variable "domain" {
  description = "The domain name for the Cloudflare zone"
  type        = string
  default     = "cowlab.org"
}

variable "lb_ip" {
  description = "The IP address for the load balancer"
  type        = string
}

variable "homelab_ip" {
  description = "The IP address for the homelab server"
  type        = string
}

variable "google_site_verification" {
  description = "Search Console domain-verification token for the zone apex. Public by design (it is published in DNS), so it is a repository variable, not a secret. Empty means the TXT record is not created."
  type        = string
  default     = ""

  validation {
    condition     = var.google_site_verification == "" || startswith(var.google_site_verification, "google-site-verification=")
    error_message = "google_site_verification must be empty or the full token from Search Console, including the `google-site-verification=` prefix. A bare token silently fails verification."
  }
}

variable "email_routing_forward_to" {
  description = "Inbox that privacy@<domain> forwards to. Verified once by Cloudflare; the address is not a secret and is committed in the unit's inputs."
  type        = string

  validation {
    condition     = can(regex("^[^@,;\\s]+@[^@,;\\s]+\\.[^@,;\\s]+$", var.email_routing_forward_to))
    error_message = "email_routing_forward_to must be a plain email address, because Cloudflare rejects the forward rule without one."
  }
}
