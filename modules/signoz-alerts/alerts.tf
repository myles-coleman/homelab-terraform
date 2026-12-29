# Sandbox + Strata detection rules (issue #74).
#
# These are the first four signals that can be expressed against telemetry the
# cluster actually has today. They are deliberately few: every rule below is
# backed by a series that the collection path (sandbox-telemetry, node-exporter,
# signoz-k8s-infra) is known to produce.
#
# Rules live in SigNoz's control-plane database, not in ClickHouse, so they are
# managed here rather than as Kubernetes manifests. The provider talks to the
# SigNoz HTTP API; CI supplies SIGNOZ_ENDPOINT and SIGNOZ_ACCESS_TOKEN.
#
# Deliberately absent:
#
#   * Strata 401 rate. Strata exposes no auth-failure counter, and its logs do
#     not record rejected requests either, so there is no honest series to alert
#     on. Adding one is an upstream/engine-image change, not a scrape change.
#   * gVisor `runsc` OOM/start failures. The debug logs live on the guest volume
#     (`/var/lib/runsc-logs`) and are not ingested yet. The pod-restart rule is
#     the coarse proxy until the sampled filelog path lands.
#   * "sustained network tx outside the proxy path". The guest egress filter
#     drops silently and exposes no counter; the sandbox pod's network bytes are
#     available, but a threshold there would be a false-positive generator
#     without a baseline.
#
# The two follow-ups are tracked on issue #74 rather than being faked here with
# a rule that can never evaluate to true.

locals {
  # One rolling evaluation shape for every rule keeps the alert history easy to
  # read: a 5-minute window, evaluated once a minute.
  rolling_evaluation = {
    rolling = {
      kind = "rolling"
      spec = {
        eval_window = "5m"
        frequency   = "1m"
      }
    }
  }

  # Rules reference the `homelab-alerts-discord` channel by display name. That
  # channel is owned by signoz-dashboards/homelab-overview and points at the
  # cluster-internal alert-relay Service, which translates SigNoz's Alertmanager
  # webhook body into a Discord message for #homelab-alerts. Keep the display
  # name in sync with that unit; the rules API only knows channels by name.
  notification_settings = {
    renotify = {
      enabled      = true
      interval     = "4h"
      alert_states = ["firing"]
    }
  }
}

# ── Notification channel ───────────────────────────────────────────────────────
# The rules API requires at least one channel. The provider's
# This unit has its own state, so it cannot reference the channel resource in
# `signoz-dashboards/homelab-overview`. The channel itself is Terraform-managed
# there (imported, not created); this unit references it by display name, which
# is what the SigNoz API stores on the rule.

# ── 1. Sandbox pod restarted ───────────────────────────────────────────────────
# `changes()` rather than `increase()`: kubelet reports the restart count as a
# gauge, and a pod replacement resets it to zero. Counting label/value changes
# catches both a same-pod restart and a fresh pod.
resource "signoz_rule" "sandbox_pod_restarted" {
  alert          = "Sandbox pod restarted"
  alert_type     = "METRIC_BASED_ALERT"
  rule_type      = "promql_rule"
  schema_version = "v2alpha1"
  description    = "The OpenCode sandbox pod has been up for less than 10 minutes, so it restarted recently. A gVisor crash, an OOM kill, or a probe failure is a security-relevant event on the untrusted node."

  annotations = {
    summary     = "Sandbox pod restarted"
    description = "pod={{$k8s.pod.name}} namespace={{$k8s.namespace.name}} uptime={{$value}}s — inspect the previous container log and /var/lib/runsc-logs on sandbox-node."
  }

  condition = {
    composite_query = {
      panel_type = "graph"
      query_type = "promql"
      unit       = "s"
      queries = [
        {
          promql = {
            type = "promql"
            spec = {
              name  = "A"
              query = "max by (\"k8s.pod.name\") ({__name__=\"k8s.pod.uptime\", \"k8s.namespace.name\"=\"agent-sandbox\"})"
            }
          }
        },
      ]
    }

    selected_query_name = "A"
    thresholds = {
      basic = {
        kind = "basic"
        spec = [
          {
            name            = "critical"
            match_type      = "at_least_once"
            op              = "below"
            target          = 600
            recovery_target = 600
            channels        = ["homelab-alerts-discord"]
          },
        ]
      }
    }
  }

  evaluation            = local.rolling_evaluation
  notification_settings = local.notification_settings
  labels = {
    severity = "critical"
    signal   = "sandbox-availability"
  }
}

# ── 2. Strata metrics stopped ──────────────────────────────────────────────────
# `up` comes from the sandbox-telemetry collector's prometheus receiver
# (`report_extra_scrape_metrics: true`). It fires when a scrape returns `up=0`.
# The collector's own disappearance is covered by the readiness rule below;
# `alert_on_absent` here produced a permanent nodata false positive.
resource "signoz_rule" "strata_scrape_down" {
  alert          = "Strata metrics scrape is down"
  alert_type     = "METRIC_BASED_ALERT"
  rule_type      = "threshold_rule"
  schema_version = "v2alpha1"
  description    = "A Strata scrape returned up=0. The model backend may be down, or the tailnet path from sandbox-node to bee-gpu-server has broken. Collector disappearance is covered by sandbox_telemetry_not_ready."

  annotations = {
    summary     = "Strata /metrics is not being scraped"
    description = "No successful scrape of 100.127.170.8:8080/metrics. Check docker-strata on bee-gpu-server and the sandbox-node tailnet route before suspecting the collector."
  }

  condition = {
    composite_query = {
      panel_type = "graph"
      query_type = "builder"
      unit       = "count"
      queries = [
        {
          builder_query = {
            type = "builder_query"
            spec = {
              metrics = {
                name   = "A"
                signal = "metrics"

                aggregations = [
                  {
                    metric_name       = "up"
                    space_aggregation = "max"
                    time_aggregation  = "max"
                  },
                ]

                filter = {
                  expression = "service.name = 'strata'"
                }

                step_interval = "60"
              }
            }
          }
        },
      ]
    }

    selected_query_name = "A"
    thresholds = {
      basic = {
        kind = "basic"
        spec = [
          {
            name            = "critical"
            match_type      = "at_least_once"
            op              = "below"
            target          = 1
            recovery_target = 1
            channels        = ["homelab-alerts-discord"]
          },
        ]
      }
    }
  }

  evaluation            = local.rolling_evaluation
  notification_settings = local.notification_settings
  labels = {
    severity = "critical"
    signal   = "strata-availability"
  }
}

# ── 2b. Sandbox telemetry collector not ready ──────────────────────────────────
# `alert_on_absent` on the Strata rule was a false-positive generator: SigNoz
# reports a nodata state for the absent-metric path even while `up=1`, and the
# overall state stays firing. Cover the collector's own disappearance with the
# kubelet readiness metric instead; the Strata rule then only fires when the
# scrape itself returns `up=0`.
resource "signoz_rule" "sandbox_telemetry_not_ready" {
  alert          = "Sandbox telemetry collector is not ready"
  alert_type     = "METRIC_BASED_ALERT"
  rule_type      = "threshold_rule"
  schema_version = "v2alpha1"
  description    = "The sandbox-telemetry collector pod is not Ready, so Strata and sandbox telemetry are not being exported."

  annotations = {
    summary     = "sandbox-telemetry collector is not ready"
    description = "k8s.container.ready is below 1 for the sandbox-telemetry collector. Check the pod on sandbox-node and its OTLP path to SigNoz."
  }

  condition = {
    composite_query = {
      panel_type = "graph"
      query_type = "builder"
      unit       = "count"
      queries = [
        {
          builder_query = {
            type = "builder_query"
            spec = {
              metrics = {
                name   = "A"
                signal = "metrics"

                aggregations = [
                  {
                    metric_name       = "k8s.container.ready"
                    space_aggregation = "min"
                    time_aggregation  = "min"
                  },
                ]

                filter = {
                  expression = "k8s.namespace.name = 'sandbox-telemetry'"
                }

                step_interval = "60"
              }
            }
          }
        },
      ]
    }

    selected_query_name = "A"
    thresholds = {
      basic = {
        kind = "basic"
        spec = [
          {
            name            = "critical"
            match_type      = "at_least_once"
            op              = "below"
            target          = 1
            recovery_target = 1
            channels        = ["homelab-alerts-discord"]
          },
        ]
      }
    }
  }

  evaluation            = local.rolling_evaluation
  notification_settings = local.notification_settings
  labels = {
    severity = "critical"
    signal   = "telemetry-availability"
  }
}

# ── 3. Guest conntrack table pressure ─────────────────────────────────────────
# node-exporter on sandbox-node runs with the conntrack collector. A scan, a
# stuck flow, or a SYN flood fills the guest's table before anything else shows
# it. 80% is the warning line; 100% starts dropping new connections.
resource "signoz_rule" "sandbox_conntrack_pressure" {
  alert          = "Sandbox guest conntrack table is over 80%"
  alert_type     = "METRIC_BASED_ALERT"
  rule_type      = "promql_rule"
  schema_version = "v2alpha1"
  description    = "The sandbox guest's conntrack table is above 80% of its 131072-entry limit. This is the first saturation signal for an egress scan or a stuck proxy flow."

  annotations = {
    summary     = "Conntrack table pressure on sandbox-node"
    description = "node={{$k8s_node_name}} entries={{$value}}. Check `conntrack -L` and the squid access log before flushing anything."
  }

  condition = {
    composite_query = {
      panel_type = "graph"
      query_type = "promql"
      unit       = "count"
      queries = [
        {
          promql = {
            type = "promql"
            spec = {
              name  = "A"
              query = "max({__name__=\"node_nf_conntrack_entries\", \"k8s_node_name\"=\"sandbox-node\"})"
            }
          }
        },
      ]
    }

    selected_query_name = "A"
    thresholds = {
      basic = {
        kind = "basic"
        spec = [
          {
            name            = "warning"
            match_type      = "at_least_once"
            op              = "above"
            target          = 104858
            recovery_target = 104858
            channels        = ["homelab-alerts-discord"]
          },
        ]
      }
    }
  }

  evaluation            = local.rolling_evaluation
  notification_settings = local.notification_settings
  labels = {
    severity = "warning"
    signal   = "sandbox-network"
  }
}

# ── 4. Squid denied egress ────────────────────────────────────────────────────
# The proxy allows only opencode.ai (spec 35) and denies every other destination;
# any TCP_DENIED line is therefore an attempt against the allowlist, not routine
# noise. The container log is already ingested by the k8s-infra filelog
# receiver; this rule counts it.
resource "signoz_rule" "squid_denied_egress" {
  alert          = "Sandbox attempted denied egress through Squid"
  alert_type     = "LOGS_BASED_ALERT"
  rule_type      = "threshold_rule"
  schema_version = "v2alpha1"
  description    = "A request reached a destination outside the Squid allowlist (only opencode.ai is allowed). This is either a prompt-injection egress attempt or a misconfigured tool."

  annotations = {
    summary     = "Squid denied a sandbox egress request"
    description = "Read the squid container log line to see the requested host. The proxy denies by design; the attempt is the signal."
  }

  condition = {
    composite_query = {
      panel_type = "graph"
      query_type = "builder"
      unit       = "count"
      queries = [
        {
          builder_query = {
            type = "builder_query"
            spec = {
              logs = {
                name          = "A"
                signal        = "logs"
                filter        = { expression = "body LIKE '%TCP_DENIED%'" }
                aggregations  = [{ expression = "count()" }]
                step_interval = "60"
              }
            }
          }
        },
      ]
    }

    selected_query_name = "A"
    thresholds = {
      basic = {
        kind = "basic"
        spec = [
          {
            name            = "critical"
            match_type      = "at_least_once"
            op              = "above"
            target          = 0
            recovery_target = 0
            channels        = ["homelab-alerts-discord"]
          },
        ]
      }
    }
  }

  evaluation            = local.rolling_evaluation
  notification_settings = local.notification_settings
  labels = {
    severity = "critical"
    signal   = "sandbox-egress"
  }
}

# ── 5. Game panel credential failures ─────────────────────────────────────────
# The panel logs structured JSON with event=credential_error and the failing
# component when its Authentik JWT verifier or SigNoz viewer key is missing,
# expired or rejected. Missing credentials fail closed and every admin request
# is denied, so this is an availability/security alert, not just a warning.
resource "signoz_rule" "game_panel_authentik_credential_error" {
  alert          = "Game panel Authentik credential error"
  alert_type     = "LOGS_BASED_ALERT"
  rule_type      = "threshold_rule"
  schema_version = "v2alpha1"
  description    = "The game panel cannot verify Authentik forward-auth JWTs, so the admin UI is failing closed. Check the Vaultwarden item and ExternalSecret, then verify the provider client secret still matches."

  annotations = {
    summary     = "Game panel Authentik JWT verification is failing closed"
    description = "Look for event=credential_error component=authentik in games-panel logs. Rotate/sync the Vaultwarden item and verify GET /readyz returns 200 after the refresh."
  }

  condition = {
    composite_query = {
      panel_type = "graph"
      query_type = "builder"
      unit       = "count"
      queries = [
        {
          builder_query = {
            type = "builder_query"
            spec = {
              logs = {
                name          = "A"
                signal        = "logs"
                filter        = { expression = "k8s.namespace.name = 'games-panel' AND body LIKE '%credential_error%' AND body LIKE '%\"component\":\"authentik\"%'" }
                aggregations  = [{ expression = "count()" }]
                step_interval = "60"
              }
            }
          }
        },
      ]
    }

    selected_query_name = "A"
    thresholds = {
      basic = {
        kind = "basic"
        spec = [
          {
            name            = "critical"
            match_type      = "at_least_once"
            op              = "above"
            target          = 0
            recovery_target = 0
            channels        = ["homelab-alerts-discord"]
          },
        ]
      }
    }
  }

  evaluation            = local.rolling_evaluation
  notification_settings = local.notification_settings
  labels = {
    severity = "critical"
    signal   = "game-panel-auth"
  }
}

resource "signoz_rule" "game_panel_signoz_credential_error" {
  alert          = "Game panel SigNoz viewer key error"
  alert_type     = "LOGS_BASED_ALERT"
  rule_type      = "threshold_rule"
  schema_version = "v2alpha1"
  description    = "The game panel SigNoz viewer key is missing, expired or rejected. Logs/history and metric charts will fail until the dedicated viewer key is rotated in Vaultwarden and synced."

  annotations = {
    summary     = "Game panel SigNoz API key is failing"
    description = "Look for event=credential_error component=signoz in games-panel logs. Create a replacement viewer key, update the Vaultwarden item, wait for ESO refresh, and revoke the old key."
  }

  condition = {
    composite_query = {
      panel_type = "graph"
      query_type = "builder"
      unit       = "count"
      queries = [
        {
          builder_query = {
            type = "builder_query"
            spec = {
              logs = {
                name          = "A"
                signal        = "logs"
                filter        = { expression = "k8s.namespace.name = 'games-panel' AND body LIKE '%credential_error%' AND body LIKE '%\"component\":\"signoz\"%'" }
                aggregations  = [{ expression = "count()" }]
                step_interval = "60"
              }
            }
          }
        },
      ]
    }

    selected_query_name = "A"
    thresholds = {
      basic = {
        kind = "basic"
        spec = [
          {
            name            = "warning"
            match_type      = "at_least_once"
            op              = "above"
            target          = 0
            recovery_target = 0
            channels        = ["homelab-alerts-discord"]
          },
        ]
      }
    }
  }

  evaluation            = local.rolling_evaluation
  notification_settings = local.notification_settings
  labels = {
    severity = "warning"
    signal   = "game-panel-signoz"
  }
}
