# Tell the humans when an account is created.
#
# Enrollment is open, so a new signup has to surface without anyone polling the
# directory. Two transports carry the same event:
#
#   * local         — the bell in the Authentik UI
#   * webhook_slack — a Discord webhook, which accepts Slack's payload shape
#
# Both go to a dedicated one-member group, NOT `authentik Admins`. Delivery fans
# out per user: the rule creates one notification for every member of
# `destination_group`, and a webhook transport posts each one. Both admin
# accounts carry the same address and the same person, so `authentik Admins`
# would post twice for every enrollment. `homelab-notify` holds the one human who
# wants the ping; `akadmin` stays break-glass and quiet.
#
# The webhook URL is a credential: anyone holding it can post to the channel. It
# is a required input from DISCORD_WEBHOOK_URL, so a missing secret fails the
# plan instead of silently leaving the transport out. Terraform records it in
# state, as it already does for the tunnel secret and the Google client secret;
# state is encrypted and access-controlled.
locals {
  # The human who gets enrollment pings. `myles` is the daily account; `akadmin`
  # is break-glass and stays out of the notification group.
  notification_username = "myles"
  notification_group    = "homelab-notify"
}

data "authentik_user" "notify" {
  username = local.notification_username
}

# `users` takes PKs. Resolving the username through the data source means a
# recreated user is picked up instead of pinning an id that no longer exists.
resource "authentik_group" "notify" {
  name  = local.notification_group
  users = [data.authentik_user.notify.pk]
}

resource "authentik_event_transport" "local" {
  name = "homelab-local"
  mode = "local"
}

# Discord's webhook endpoint is not Slack-compatible enough for the
# `webhook_slack` mode: Authentik sends a Slack body with an `attachments` array,
# and Discord answers `400 {"attachments": ["0"]}` because it reads that field as
# uploaded files. Use the generic webhook mode with a mapping that produces the
# one field Discord actually needs.
resource "authentik_property_mapping_notification" "discord" {
  name = "discord-enrollment-body"

  expression = <<-EOT
    model = notification.event.context.get("model", {})
    name = model.get("name") or "unknown"
    pk = model.get("pk") or "?"
    return {
        "content": f"New Authentik enrollment: {name} (pk {pk})"
    }
  EOT
}

resource "authentik_event_transport" "discord" {
  name                 = "homelab-discord"
  mode                 = "webhook"
  webhook_url          = var.discord_webhook_url
  webhook_mapping_body = authentik_property_mapping_notification.discord.id
  send_once            = true
}

# The rule is bound to an expression rather than the Event Matcher policy.
#
# The matcher compares its `app` field to `Event.app`, which is the emitting
# middleware (`authentik.events.middleware`), not the model's app label; setting
# it made the policy never pass. The provider also cannot clear that field on
# update, so a config with `app` omitted left the old value live and the drift
# invisible. The expression reads the event context directly — the same fields the
# matcher's model check uses — and is explicit about "a user was created".
resource "authentik_policy_expression" "user_created" {
  name = "enrollment-user-created-expression"

  expression = <<-EOT
    event = request.context.get("event")
    if not event:
        return False

    model = event.context.get("model", {})
    return (
        event.action == "model_created"
        and model.get("app") == "authentik_core"
        and model.get("model_name") == "user"
    )
  EOT
}

resource "authentik_event_rule" "enrollment" {
  name              = "New enrollment"
  severity          = "notice"
  transports        = [authentik_event_transport.local.id, authentik_event_transport.discord.id]
  destination_group = authentik_group.notify.id
}

resource "authentik_policy_binding" "enrollment_event_rule" {
  target = authentik_event_rule.enrollment.id
  policy = authentik_policy_expression.user_created.id
  order  = 0
}
