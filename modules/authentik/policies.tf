# Authorization is expressed as policy bindings. An application with neither a
# group binding nor `any_authenticated` gets no binding, so
# `policy_engine_mode = "any"` admits nobody. Fail closed.
locals {
  app_group_bindings = merge([
    for app_key, app in var.applications : {
      for group_key in app.groups :
      "${app_key}/${group_key}" => {
        app   = app_key
        group = group_key
      }
    }
  ]...)
  oauth2_app_group_bindings = merge([
    for app_key, app in var.oauth2_applications : {
      for group_key in app.groups :
      "oauth2:${app_key}/${group_key}" => {
        app   = app_key
        group = group_key
      }
    }
  ]...)
}

# One id map over both group sources, so a binding does not care whether the
# group is declared here or only read: managed groups come from the resource,
# existing ones from the data source.
locals {
  group_ids = merge(
    { for key, group in authentik_group.this : key => group.id },
    { for key, group in data.authentik_group.existing : key => group.id },
  )
}

resource "authentik_policy_binding" "app_group" {
  for_each = local.app_group_bindings

  target = authentik_application.apps[each.value.app].uuid
  group  = local.group_ids[each.value.group]
  order  = 0
}

resource "authentik_policy_binding" "oauth2_app_group" {
  for_each = local.oauth2_app_group_bindings

  target = authentik_application.oauth2_apps[each.value.app].uuid
  group  = local.group_ids[each.value.group]
  order  = 0
}

check "every_group_is_declared" {
  assert {
    condition = alltrue([
      for binding in values(local.app_group_bindings) :
      contains(concat(keys(var.groups), keys(var.existing_groups)), binding.group)
    ])
    error_message = "An application references a group that is neither declared in var.groups nor listed in var.existing_groups. Add it to one of them first; the policy binding would otherwise fail with an invalid index."
  }
}

check "every_oauth2_group_is_declared" {
  assert {
    condition = alltrue([
      for binding in values(local.oauth2_app_group_bindings) :
      contains(concat(keys(var.groups), keys(var.existing_groups)), binding.group)
    ])
    error_message = "An OAuth2 application references a group that is neither declared in var.groups nor listed in var.existing_groups. Add it to one of them first; the policy binding would otherwise fail with an invalid index."
  }
}

# The launcher's audience is "anyone with an account", which no group can
# express: enrollment is open, and membership of `homelab` is assigned per user
# afterwards. An application that sets `any_authenticated` gets this one
# non-group binding instead of the bindings above.
#
# `is_authenticated` alone is not enough: a disabled account must not keep a
# forward-auth session alive, so require `is_active` too.
locals {
  any_authenticated_apps = {
    for app_key, app in var.applications : app_key => app
    if app.any_authenticated
  }
}

resource "authentik_policy_expression" "any_authenticated" {
  count = length(local.any_authenticated_apps) > 0 ? 1 : 0

  name       = "application-any-authenticated"
  expression = "return request.user.is_authenticated and request.user.is_active"
}

resource "authentik_policy_binding" "app_any_authenticated" {
  for_each = local.any_authenticated_apps

  target = authentik_application.apps[each.key].uuid
  policy = one(authentik_policy_expression.any_authenticated[*].id)
  order  = 0
}
