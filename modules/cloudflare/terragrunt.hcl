include {
  path = find_in_parent_folders("root.hcl")
}

locals {
  common_inputs              = yamldecode(file(find_in_parent_folders("common-inputs.yaml")))
  google_oauth_client_id     = get_env("GOOGLE_OAUTH_CLIENT_ID")
  google_oauth_client_secret = get_env("GOOGLE_OAUTH_CLIENT_SECRET")
  allowed_emails             = [for email in split(",", get_env("ALLOWED_EMAILS")) : trimspace(replace(email, "\"", ""))]
  # Public value from Search Console; empty until the domain is verified, and an
  # empty value creates no TXT record rather than an empty one.
  google_site_verification = get_env("GOOGLE_SITE_VERIFICATION", "")
}

inputs = {
  domain                     = local.common_inputs.domain
  cloudflare_account_id      = "2d5355a5b98f357a3fb2faf0c1bfc397"
  cloudflare_zone_id         = "69f233ea91536ada17282a49b70420cf"
  lb_ip                      = "10.0.0.99"
  homelab_ip                 = "10.0.0.150"
  google_oauth_client_id     = local.google_oauth_client_id
  google_oauth_client_secret = local.google_oauth_client_secret
  google_site_verification   = local.google_site_verification
  # Public, and deliberately committed: Cloudflare emails this inbox a one-time
  # verification link, and the forward rule cannot be created until it is
  # clicked. A repository variable would add a step with no secret to protect.
  email_routing_forward_to = "mylescoleman05@gmail.com"
  allowed_emails           = local.allowed_emails
}

generate "provider" {
  path      = "_provider.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<EOF
provider "cloudflare" {
  # The API token is read from the CLOUDFLARE_API_TOKEN environment variable, so
  # it is never written into this generated file or into Terraform state.
}
EOF
}
