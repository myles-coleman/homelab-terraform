# Groups that exist in Authentik but are not managed by this unit.
#
# The reason to have this at all is secrets. A forward-auth application that
# needs HTTP-Basic credentials to reach its backend stores them as attributes on
# the allowed group (`app_username` / `app_password`). Managing such a group here
# would put the password in this unit's state, which everything else in this
# repository is careful to avoid: the provider token is a variable reference, and
# `_provider.tf` is generated precisely so no credential is written there.
#
# So the group and its attributes stay operator-owned, and this unit only reads
# the group to bind it to an application. Everything it does manage — the
# provider, the application, the binding — is non-secret.
data "authentik_group" "existing" {
  for_each = var.existing_groups

  name = each.value
}
