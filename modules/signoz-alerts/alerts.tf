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

# ── 5. Node NotReady ──────────────────────────────────────────────────────────
# kubeletstats reports k8s.node.condition_ready as 1 for Ready and 0 otherwise.
# A node that is NotReady may still hold workloads that have not been evicted;
# alert before the eviction timeout hides the cause.
resource "signoz_rule" "node_not_ready" {
  alert          = "Kubernetes node is NotReady"
  alert_type     = "METRIC_BASED_ALERT"
  rule_type      = "promql_rule"
  schema_version = "v2alpha1"
  description    = "A node reports k8s.node.condition_ready below 1. Workloads on it may be evicted or unreachable; check node connectivity, kubelet, and disk or memory pressure."

  annotations = {
    summary     = "Kubernetes node is NotReady"
    description = "k8s.node.condition_ready for {{$k8s.node.name}} is {{$value}}. Check the node's kubelet, network, and recent system logs."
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
              query = "min by (\"k8s.node.name\") ({__name__=\"k8s.node.condition_ready\"})"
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
    signal   = "node-health"
  }
}

# ── 6. Node memory pressure ───────────────────────────────────────────────────
# Use available vs allocatable rather than raw usage: the kubelet's "usage"
# includes reclaimable page cache and sits near 100% on healthy nodes (the
# node2 page-cache incident had only 79 MiB actually available).
resource "signoz_rule" "node_memory_pressure" {
  alert          = "Node memory available below 10 percent"
  alert_type     = "METRIC_BASED_ALERT"
  rule_type      = "promql_rule"
  schema_version = "v2alpha1"
  description    = "Node memory available is below 10 percent of allocatable memory. Scheduler pressure and kubelet starvation follow; identify the workload before it evicts critical pods."

  annotations = {
    summary     = "Node memory is nearly exhausted"
    description = "Node {{$k8s.node.name}} has about {{$value}}% of allocatable memory in use (available below 10%). Check top pods and recent page-cache or workload growth on that node."
  }

  condition = {
    composite_query = {
      panel_type = "graph"
      query_type = "promql"
      unit       = "percent"
      queries = [
        {
          promql = {
            type = "promql"
            spec = {
              name  = "A"
              query = "100 * (1 - max by (\"k8s.node.name\") ({__name__=\"k8s.node.memory.available\"}) / max by (\"k8s.node.name\") ({__name__=\"k8s.node.allocatable_memory\"}))"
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
            target          = 90
            recovery_target = 90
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
    signal   = "node-capacity"
  }
}

# ── 7. Node filesystem usage ──────────────────────────────────────────────────
# kubeletstats reports nodefs available/capacity; alert at 85% used before the
# kubelet DiskPressure threshold starts evicting pods.
resource "signoz_rule" "node_filesystem_usage" {
  alert          = "Node filesystem is over 85 percent used"
  alert_type     = "METRIC_BASED_ALERT"
  rule_type      = "promql_rule"
  schema_version = "v2alpha1"
  description    = "A node's filesystem has less than 15 percent free space. At 100 percent kubelet DiskPressure evicts pods and container logs/emptyDirs fail."

  annotations = {
    summary     = "Node filesystem is filling"
    description = "Node {{$k8s.node.name}} is using about {{$value}}% of its filesystem capacity. Check images, logs, and emptyDirs on that node."
  }

  condition = {
    composite_query = {
      panel_type = "graph"
      query_type = "promql"
      unit       = "percent"
      queries = [
        {
          promql = {
            type = "promql"
            spec = {
              name  = "A"
              query = "100 * (1 - max by (\"k8s.node.name\") ({__name__=\"k8s.node.filesystem.available\"}) / max by (\"k8s.node.name\") ({__name__=\"k8s.node.filesystem.capacity\"}))"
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
            target          = 85
            recovery_target = 85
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
    signal   = "node-capacity"
  }
}

# ── 8. PVC usage ──────────────────────────────────────────────────────────────
# Generic guard for every PersistentVolumeClaim, complementing the tighter 80%
# ClickHouse-specific rule in signoz-dashboards/homelab-overview. At 90% there
# is still room to grow or migrate before the volume fills.
resource "signoz_rule" "pvc_usage_high" {
  alert          = "PersistentVolumeClaim is over 90 percent used"
  alert_type     = "METRIC_BASED_ALERT"
  rule_type      = "promql_rule"
  schema_version = "v2alpha1"
  description    = "A PersistentVolumeClaim has less than 10 percent free space. A full filesystem can make the workload fail writes and CrashLoop."

  annotations = {
    summary     = "PersistentVolumeClaim is nearly full"
    description = "PVC {{$k8s.namespace.name}}/{{$k8s.persistentvolumeclaim.name}} is using about {{$value}}% of its capacity. Check the workload's data growth and expand or clean up the volume."
  }

  condition = {
    composite_query = {
      panel_type = "graph"
      query_type = "promql"
      unit       = "percent"
      queries = [
        {
          promql = {
            type = "promql"
            spec = {
              name  = "A"
              query = "100 * (1 - max by (\"k8s.namespace.name\", \"k8s.persistentvolumeclaim.name\") ({__name__=\"k8s.volume.available\", \"k8s.volume.type\"=\"persistentVolumeClaim\"}) / max by (\"k8s.namespace.name\", \"k8s.persistentvolumeclaim.name\") ({__name__=\"k8s.volume.capacity\", \"k8s.volume.type\"=\"persistentVolumeClaim\"}))"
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
            target          = 90
            recovery_target = 90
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
    signal   = "storage-capacity"
  }
}

# ── 9. Pi 5 thermal ───────────────────────────────────────────────────────────
# node_exporter reports CPU zone temperature in celsius. 80 C is the Pi 5 soft
# throttle line (the Pi 5 Thermal dashboard marks 70 warm and 80 hot).
resource "signoz_rule" "node_thermal_high" {
  alert          = "Pi node CPU temperature above 80 C"
  alert_type     = "METRIC_BASED_ALERT"
  rule_type      = "promql_rule"
  schema_version = "v2alpha1"
  description    = "A node's thermal zone is at or above the Pi 5 throttling threshold. Sustained heat throttles CPU and stresses storage; check airflow, fan, and load."

  annotations = {
    summary     = "Node CPU temperature is high"
    description = "Node {{$k8s_node_name}} reported {{$value}} C. Check the Pi 5 fan, airflow, and recent CPU load."
  }

  condition = {
    composite_query = {
      panel_type = "graph"
      query_type = "promql"
      unit       = "celsius"
      queries = [
        {
          promql = {
            type = "promql"
            spec = {
              name  = "A"
              query = "max by (\"k8s_node_name\") ({__name__=\"node_thermal_zone_temp\"})"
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
            target          = 80
            recovery_target = 80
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
    signal   = "node-thermal"
  }
}

# ── 10. Longhorn volume health ────────────────────────────────────────────────
# Longhorn exports one series per robustness state per volume, valued 1 for the
# current state. Any degraded or faulted volume means a replica is missing or
# the volume is at risk. Longhorn metrics are scraped from every manager pod by
# the signoz-k8s-infra otel-agent; see homelab-cluster's
# manifests/cluster/longhorn/kustomization.yaml for the pod annotations and
# manifests/cluster/signoz-k8s-infra/values.yaml for the namespace allowlist.
resource "signoz_rule" "longhorn_volume_unhealthy" {
  alert          = "Longhorn volume is degraded or faulted"
  alert_type     = "METRIC_BASED_ALERT"
  rule_type      = "promql_rule"
  schema_version = "v2alpha1"
  description    = "A Longhorn volume reports robustness degraded or faulted. Storage replication has lost a replica or the volume is at risk; check the node/disk and volume in Longhorn UI."

  annotations = {
    summary     = "Longhorn volume is degraded or faulted"
    description = "Volume {{$pvc}} in namespace {{$pvc_namespace}} is {{$state}}. Check the Longhorn volume and the nodes holding its replicas."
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
              query = "max by (\"pvc\", \"pvc_namespace\", \"state\") ({__name__=\"longhorn_volume_robustness\", \"state\"=~\"degraded|faulted\"})"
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
    signal   = "storage-health"
  }
}

# ── 11. Longhorn backups overdue ──────────────────────────────────────────────
# longhorn_volume_last_backup_at is a Unix timestamp; the daily recurring job
# runs at 02:00. Two missed days (48h) is the warning line, leaving time to
# investigate before a restore would need older data. Volumes that have never
# been backed up report 0 and immediately exceed the threshold.
#
# The SigNoz ClickHouse PVC is deliberately excluded from the shared Longhorn
# backup job (homelab-cluster: it is high-churn observability telemetry whose
# backup dominated S3 request cost); its last-backup timestamp therefore ages
# out by design and must not page.
resource "signoz_rule" "longhorn_backup_overdue" {
  alert          = "Longhorn volume backup is overdue"
  alert_type     = "METRIC_BASED_ALERT"
  rule_type      = "promql_rule"
  schema_version = "v2alpha1"
  description    = "A Longhorn volume's last successful backup is more than 48 hours old, or it has never been backed up. Check the backup-job RecurringJob, backup target S3 credentials, and Longhorn backup state. The ClickHouse telemetry PVC is excluded by design."

  annotations = {
    summary     = "Longhorn backup is overdue"
    description = "Volume {{$pvc}} in namespace {{$pvc_namespace}} last succeeded {{$value}} seconds ago (threshold 172800s / 48h). Check the Longhorn backup job and S3 target."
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
              query = "min by (\"pvc\", \"pvc_namespace\") (time() - {__name__=\"longhorn_volume_last_backup_at\", \"pvc\"!=\"data-volumeclaim-template-chi-signoz-clickhouse-cluster-0-0-0\"})"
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
            target          = 172800
            recovery_target = 172800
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
    signal   = "backup"
  }
}

# ── 12. Agent mTLS leaf certificates expiring ─────────────────────────────────
# cert-manager exposes certmanager_certificate_expiration_timestamp_seconds from
# the annotated controller pod (homelab-cluster: manifests/cluster/cert-manager
# and signoz-k8s-infra's cert-manager namespace allowlist). The series is a
# future Unix timestamp, so remaining seconds are `expiration - time()` (not
# `time() - expiration`). Leaves are 30-day certs renewed 7 days before expiry.
# Requiring the condition for the full 5m window avoids firing on the brief
# boundary while cert-manager renews.
resource "signoz_rule" "agent_mtls_leaf_certificate_expiring" {
  alert          = "Agent mTLS leaf certificate expires in under 7 days"
  alert_type     = "METRIC_BASED_ALERT"
  rule_type      = "promql_rule"
  schema_version = "v2alpha1"
  description    = "A validator or publisher leaf certificate has less than seven days remaining. cert-manager should have renewed it at renewBefore=168h; an imminent expiry is a handshake failure risk for the agent broker."

  annotations = {
    summary     = "Agent mTLS leaf certificate is expiring"
    description = "Certificate {{$namespace}}/{{$name}} expires in about {{$value}} seconds (under 7 days / 604800s). Check cert-manager Certificate status and the CA ClusterIssuer, then reissue leaves if needed."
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
              query = "max by (\"namespace\", \"name\") ({__name__=\"certmanager_certificate_expiration_timestamp_seconds\", \"namespace\"=~\"agent-validator|agent-publisher\"}) - time()"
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
            match_type      = "all_the_times"
            op              = "below"
            target          = 604800
            recovery_target = 604800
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
    signal   = "agent-mtls-certs"
  }
}

# ── 13. Agent mTLS CA certificate expiring ────────────────────────────────────
# The CA is one year with renewBefore=720h (30 days) and rotationPolicy Never;
# cert-manager renews the certificate with the same key, while the key itself is
# rotated manually per the agent-mtls-rotation runbook. Alert a month early.
resource "signoz_rule" "agent_mtls_ca_certificate_expiring" {
  alert          = "Agent mTLS CA certificate expires in under 30 days"
  alert_type     = "METRIC_BASED_ALERT"
  rule_type      = "promql_rule"
  schema_version = "v2alpha1"
  description    = "The agent-mtls-ca certificate in cert-manager has less than 30 days remaining. cert-manager should renew it at 720h before expiry; if it has not, renewal is failing or the CA needs manual attention."

  annotations = {
    summary     = "Agent mTLS CA certificate is expiring"
    description = "Certificate {{$namespace}}/{{$name}} expires in about {{$value}} seconds (under 30 days / 2592000s). Check cert-manager logs and follow agent-mtls-rotation.md before leaves lose trust."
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
              query = "max by (\"namespace\", \"name\") ({__name__=\"certmanager_certificate_expiration_timestamp_seconds\", \"namespace\"=\"cert-manager\", \"name\"=\"agent-mtls-ca\"}) - time()"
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
            match_type      = "all_the_times"
            op              = "below"
            target          = 2592000
            recovery_target = 2592000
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
    signal   = "agent-mtls-certs"
  }
}

# ── 14. cert-manager Certificate not Ready ────────────────────────────────────
# certmanager_certificate_ready_status has condition=True/False/Unknown series
# with 0/1 values. A sustained False means renewal or issuance is failing (for
# example ACME DNS-01 or the agent-mtls CA issuer). Covers the internal wildcard
# certificate as well as every agent/publisher certificate.
resource "signoz_rule" "cert_manager_certificate_not_ready" {
  alert          = "cert-manager Certificate is not Ready"
  alert_type     = "METRIC_BASED_ALERT"
  rule_type      = "promql_rule"
  schema_version = "v2alpha1"
  description    = "A cert-manager Certificate reports Ready=False for the full evaluation window. Renewal or issuance is failing; check the Certificate events, ClusterIssuer, and DNS-01/acme or CA secret."

  annotations = {
    summary     = "cert-manager Certificate is not Ready"
    description = "Certificate {{$namespace}}/{{$name}} has Ready=False. Check kubectl -n {{$namespace}} describe certificate {{$name}} and cert-manager logs."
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
              query = "max by (\"namespace\", \"name\") ({__name__=\"certmanager_certificate_ready_status\", \"condition\"=\"False\"})"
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
            match_type      = "all_the_times"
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
    signal   = "cert-manager"
  }
}

# ── 15. Internal wildcard certificate expires soon ────────────────────────────
# The Traefik wildcard certificate is managed by cert-manager. Gatus probes the
# public endpoints and fails under 48h; this gives a 7-day warning if a renewal
# has stalled before the external probes begin failing.
resource "signoz_rule" "traefik_wildcard_certificate_expiring" {
  alert          = "Internal wildcard certificate expires in under 7 days"
  alert_type     = "METRIC_BASED_ALERT"
  rule_type      = "promql_rule"
  schema_version = "v2alpha1"
  description    = "The Traefik cowlab-wildcard certificate has less than seven days remaining. cert-manager renewal is failing; Gatus external checks would start failing at 48h."

  annotations = {
    summary     = "Wildcard TLS certificate is expiring"
    description = "Certificate {{$namespace}}/{{$name}} expires in about {{$value}} seconds (under 7 days / 604800s). Check the letsencrypt-production Certificate, DNS-01 solver, and Cloudflare token."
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
              query = "max by (\"namespace\", \"name\") ({__name__=\"certmanager_certificate_expiration_timestamp_seconds\", \"namespace\"=\"traefik\", \"name\"=\"cowlab-wildcard\"}) - time()"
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
            match_type      = "all_the_times"
            op              = "below"
            target          = 604800
            recovery_target = 604800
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
    signal   = "cert-manager"
  }
}

# ── 16. Foundation pods in a crash-loop or failure state ──────────────────────
# k8s.container.status.reason emits one series per known container reason with
# 1 for the current reason and 0 otherwise, so a healthy cluster sits at 0 and
# there is no nodata false positive. This catches CrashLoopBackOff, image/config
# failures, OOMKilled and ContainerCannotRun in the foundation namespaces that
# ArgoCD Degraded alerts may not surface cleanly (DaemonSet/control-plane pods,
# restarts that do not change Application health). Absolute
# k8s.container.restarts is not used: it is cumulative (longhorn engine-image
# pods are historically >900) and resets on pod replacement, so it cannot
# distinguish an old restart from a new crash-loop. A single restart during a
# rollout or node reboot does not enter CrashLoopBackOff and does not alert.
resource "signoz_rule" "core_pod_container_failure_state" {
  alert          = "Foundation pod container is crash-looping or failing"
  alert_type     = "METRIC_BASED_ALERT"
  rule_type      = "promql_rule"
  schema_version = "v2alpha1"
  description    = "A container in a foundation namespace reports CrashLoopBackOff, CreateContainerConfigError, ImagePullBackOff, ErrImagePull, ContainerCannotRun, or OOMKilled. ArgoCD Application health does not reliably cover DaemonSet and control-plane pods or restarts that leave the Application Healthy."

  annotations = {
    summary     = "Foundation pod container is failing"
    description = "{{$k8s.namespace.name}}/{{$k8s.pod.name}} container {{$k8s.container.name}} reports reason {{$k8s.container.status.reason}}. Inspect kubectl -n {{$k8s.namespace.name}} describe pod {{$k8s.pod.name}} and its previous logs."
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
              query = "max by (\"k8s.namespace.name\", \"k8s.pod.name\", \"k8s.container.name\", \"k8s.container.status.reason\") ({__name__=\"k8s.container.status.reason\", \"k8s.container.status.reason\"=~\"CrashLoopBackOff|CreateContainerConfigError|ErrImagePull|ImagePullBackOff|ContainerCannotRun|OOMKilled\", \"k8s.namespace.name\"=~\"kube-system|traefik|cert-manager|external-secrets|longhorn-system|authentik|signoz|argocd|alert-relay|gatus|dex|metallb-system\"})"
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
    signal   = "pod-health"
  }
}

# ── 17. Production and remote-homepage apps below desired replicas ────────────
# k8s_cluster emits k8s.deployment.available and k8s.deployment.desired per
# Deployment. The ratio covers both a full outage (zero available) and a
# degraded multi-replica app (for example, one of two replicas gone after a node
# loss). `all_the_times` over the 5m rolling window keeps a short rolling-update
# dip below nominal from paging with a false positive; a deployment that stays
# below desired for five minutes is a real capacity or scheduling failure.
#
# The workload list is the production-tier labelled set plus the remote-homepage
# apps that are still blocked on stateful migrations (seerr/open-webui/
# copyparty) and the Authentik server/worker. Keep it in sync with
# homelab-cluster/docs/reference/production-tier.md and the verify-production-tier
# script when a workload is promoted. Jellyfin is off-cluster and alertable only
# through Gatus's direct /health probe, not Kubernetes deployment metrics.
# authentik-error-page is deliberate operational fallback, not an app tier.
resource "signoz_rule" "production_app_availability" {
  alert          = "Production app is below desired replicas"
  alert_type     = "METRIC_BASED_ALERT"
  rule_type      = "promql_rule"
  schema_version = "v2alpha1"
  description    = "A production-tier or remote-homepage Deployment has stayed below its desired available replicas for the full 5-minute window. This covers both zero available replicas (an outage) and a consistently degraded multi-replica app."

  annotations = {
    summary     = "Production app is unavailable or degraded"
    description = "{{$k8s.namespace.name}}/{{$k8s.deployment.name}} is at {{$value}}% of desired available replicas for 5 minutes. Inspect kubectl -n {{$k8s.namespace.name}} get deploy {{$k8s.deployment.name}} -o wide, rs, pods, and events."
  }

  condition = {
    composite_query = {
      panel_type = "graph"
      query_type = "promql"
      unit       = "percent"
      queries = [
        {
          promql = {
            type = "promql"
            spec = {
              name  = "A"
              query = "100 * (min by (\"k8s.namespace.name\", \"k8s.deployment.name\") ({__name__=\"k8s.deployment.available\", \"k8s.namespace.name\"=~\"home-remote|external-proxy|mexico|authentik|jellyseerr|open-webui|copyparty\", \"k8s.deployment.name\"=~\"home-remote|external-proxy|mexico|authentik-server|authentik-worker|authentik-outpost|seerr|open-webui|copyparty\"}) / max by (\"k8s.namespace.name\", \"k8s.deployment.name\") ({__name__=\"k8s.deployment.desired\", \"k8s.namespace.name\"=~\"home-remote|external-proxy|mexico|authentik|jellyseerr|open-webui|copyparty\", \"k8s.deployment.name\"=~\"home-remote|external-proxy|mexico|authentik-server|authentik-worker|authentik-outpost|seerr|open-webui|copyparty\"}))"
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
            match_type      = "all_the_times"
            op              = "below"
            target          = 100
            recovery_target = 100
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
    signal   = "production-availability"
  }
}
