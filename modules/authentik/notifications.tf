# Tell the admins when an account is created.
#
# Enrollment is open, so the user list is the review surface the household sees
# before deciding who joins `homelab`. A local transport keeps that signal inside
# Authentik — it appears on the notification bell for members of `authentik
# Admins` — and needs neither SMTP nor an external webhook. Switching to email
# or a webhook later is a transport change, not a rule change.
#
# The rule is bound to an Event Matcher policy rather than an expression: the
# fields below are exactly "a user was created", which is the matcher's job.
data "authentik_group" "admins" {
  name = "authentik Admins"
}

resource "authentik_event_transport" "local" {
  name = "homelab-local"
  mode = "local"
}

resource "authentik_policy_event_matcher" "user_created" {
  name   = "enrollment-user-created"
  app    = "authentik.core"
  model  = "authentik_core.user"
  action = "model_created"
}

resource "authentik_event_rule" "enrollment" {
  name              = "New enrollment"
  severity          = "notice"
  transports        = [authentik_event_transport.local.id]
  destination_group = data.authentik_group.admins.id
}

resource "authentik_policy_binding" "enrollment_event_rule" {
  target = authentik_event_rule.enrollment.id
  policy = authentik_policy_event_matcher.user_created.id
  order  = 0
}
