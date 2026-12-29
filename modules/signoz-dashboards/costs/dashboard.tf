# Costs dashboard (SigNoz v2 / Perses schema v6).
#
# Managed by Terragrunt. State is isolated per dashboard unit.
#
# Series are produced by the cost-exporter CronJob in homelab-cluster
# (manifests/cluster/signoz-k8s-infra/cost-exporter-*.yaml):
#
#   cost.daily.usd        daily finished UTC day billed in USD, attributes:
#                         cost.source (aws|opencode), cost.kind
#                         (service|usage|subscription), cost.basis=paid,
#                         cost.currency, plus cost.service (aws) or
#                         cost.provider/cost.model (balance-billed rows)
#   cost.daily.go_usage.usd
#                         daily OpenCode Go allowance usage at list price (not
#                         billed spend), cost.provider=opencode-go, cost.model,
#                         cost.basis=allowance
#   cost.go.allowance.percent
#                         latest OpenCode Go allowance percent by cost.window
#                         (rolling|weekly|monthly), cost.status, cost.resets_at
#   cost.daily.tokens     daily OpenCode tokens by cost.provider/cost.model and
#                         token.type (input|output|cache_read|cache_write_5m|
#                         cache_write_1h)
#   cost.month_to_date.usd and cost.last_month.usd
#                         latest calendar-month billed totals by cost.source,
#                         timestamped at each exporter run
#
# The exporter republishes the last 30 finished days on every daily run so
# revised AWS costs replace the earlier value. Each day is stored at 00:00 UTC
# of that day; time_aggregation = max collapses the duplicate samples within a
# day bucket. Every panel pins last_1_month because the exporter runs daily and
# the SigNoz global default range is shorter than one day.
#
# AWS costs are Cost Explorer UnblendedCost grouped by SERVICE. OpenCode budgeted
# spend is Console Usage Export balance-billed usage (provider `opencode`) plus
# the flat $10/mo Go subscription amortised over each UTC month's days.
# `opencode-go` usage within the Go plan is covered by the subscription; its
# export `cost_usd` is the list-price allowance value and is tracked separately
# from billed USD. Monthly totals can differ from the daily bars by today's
# partial OpenCode usage, which is included in the month-to-date summary at the
# exporter run time. The `cost.basis=paid` filter keeps pre-fix stored samples
# (which counted Go allowance as billed spend) out of the billed panels.

resource "signoz_dashboard" "costs" {
  schema_version = "v6"
  name           = "costs"
  tags = [
    { key = "tag", value = "homelab" },
    { key = "tag", value = "cost" },
  ]

  spec = {
    display = {
      name        = "Costs"
      description = "Billed spend of everything deployed: AWS Cost Explorer by service plus OpenCode balance-billed model usage and the Go subscription, with Go plan allowance tracked separately. Sources update daily from the cost-exporter CronJob."
    }
    links = []

    variables = []

    panels = {
      "month_total" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "This month total (USD)"
            description = "Latest month-to-date billed total from the exporter: AWS UnblendedCost plus OpenCode balance-billed usage and amortised Go subscription (Go-covered usage excluded)."
          }
          links = []
          plugin = {
            number_panel = {
              kind = "signoz/NumberPanel"
              spec = {
                visualization = {
                  time_preference = "last_1_month"
                }
                formatting = {
                  unit              = "short"
                  decimal_precision = "2"
                }
              }
            }
          }
          queries = [
            {
              kind = "scalar"
              spec = {
                name = "A"
                plugin = {
                  builder_query = {
                    kind = "signoz/BuilderQuery"
                    spec = {
                      metrics = {
                        name          = "A"
                        step_interval = "86400"
                        signal        = "metrics"
                        aggregations = [
                          {
                            metric_name       = "cost.month_to_date.usd"
                            time_aggregation  = "latest"
                            space_aggregation = "sum"
                            reduce_to         = "last"
                          },
                        ]
                        filter = {
                          expression = "cost.basis = 'paid'"
                        }
                        having = {
                          expression = ""
                        }
                        legend = "This month"
                      }
                    }
                  }
                }
              }
            },
          ]
        }
      }
      "aws_month_total" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "AWS this month (USD)"
            description = "Latest month-to-date AWS UnblendedCost from Cost Explorer across every service, including the cost exporter's own API charge."
          }
          links = []
          plugin = {
            number_panel = {
              kind = "signoz/NumberPanel"
              spec = {
                visualization = {
                  time_preference = "last_1_month"
                }
                formatting = {
                  unit              = "short"
                  decimal_precision = "2"
                }
              }
            }
          }
          queries = [
            {
              kind = "scalar"
              spec = {
                name = "A"
                plugin = {
                  builder_query = {
                    kind = "signoz/BuilderQuery"
                    spec = {
                      metrics = {
                        name          = "A"
                        step_interval = "86400"
                        signal        = "metrics"
                        aggregations = [
                          {
                            metric_name       = "cost.month_to_date.usd"
                            time_aggregation  = "latest"
                            space_aggregation = "sum"
                            reduce_to         = "last"
                          },
                        ]
                        filter = {
                          expression = "cost.source = 'aws' AND cost.basis = 'paid'"
                        }
                        having = {
                          expression = ""
                        }
                        legend = "AWS"
                      }
                    }
                  }
                }
              }
            },
          ]
        }
      }
      "models_month_total" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "Models this month (USD)"
            description = "Latest month-to-date billed OpenCode cost: balance-billed provider usage plus the $10/mo Go subscription amortised over the month; Go-covered usage is excluded."
          }
          links = []
          plugin = {
            number_panel = {
              kind = "signoz/NumberPanel"
              spec = {
                visualization = {
                  time_preference = "last_1_month"
                }
                formatting = {
                  unit              = "short"
                  decimal_precision = "2"
                }
              }
            }
          }
          queries = [
            {
              kind = "scalar"
              spec = {
                name = "A"
                plugin = {
                  builder_query = {
                    kind = "signoz/BuilderQuery"
                    spec = {
                      metrics = {
                        name          = "A"
                        step_interval = "86400"
                        signal        = "metrics"
                        aggregations = [
                          {
                            metric_name       = "cost.month_to_date.usd"
                            time_aggregation  = "latest"
                            space_aggregation = "sum"
                            reduce_to         = "last"
                          },
                        ]
                        filter = {
                          expression = "cost.source = 'opencode' AND cost.basis = 'paid'"
                        }
                        having = {
                          expression = ""
                        }
                        legend = "Models"
                      }
                    }
                  }
                }
              }
            },
          ]
        }
      }
      "last_month_total" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "Last month total (USD)"
            description = "Previous calendar month billed total: AWS UnblendedCost plus OpenCode balance-billed usage plus the full Go subscription fee."
          }
          links = []
          plugin = {
            number_panel = {
              kind = "signoz/NumberPanel"
              spec = {
                visualization = {
                  time_preference = "last_1_month"
                }
                formatting = {
                  unit              = "short"
                  decimal_precision = "2"
                }
              }
            }
          }
          queries = [
            {
              kind = "scalar"
              spec = {
                name = "A"
                plugin = {
                  builder_query = {
                    kind = "signoz/BuilderQuery"
                    spec = {
                      metrics = {
                        name          = "A"
                        step_interval = "86400"
                        signal        = "metrics"
                        aggregations = [
                          {
                            metric_name       = "cost.last_month.usd"
                            time_aggregation  = "latest"
                            space_aggregation = "sum"
                            reduce_to         = "last"
                          },
                        ]
                        filter = {
                          expression = "cost.basis = 'paid'"
                        }
                        having = {
                          expression = ""
                        }
                        legend = "Last month"
                      }
                    }
                  }
                }
              }
            },
          ]
        }
      }
      "daily_by_source" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "Daily spend by source (USD)"
            description = "Finished UTC days: AWS (all services) versus billed OpenCode cost (balance-billed usage plus amortised Go subscription). Go-covered usage is excluded."
          }
          links = []
          plugin = {
            time_series_panel = {
              kind = "signoz/TimeSeriesPanel"
              spec = {
                visualization = {
                  time_preference = "last_1_month"
                  fill_spans      = false
                }
                formatting = {
                  unit              = "short"
                  decimal_precision = "2"
                }
                chart_appearance = {
                  line_interpolation = "linear"
                  show_points        = true
                  line_style         = "solid"
                  fill_mode          = "none"
                  span_gaps = {
                    fill_only_below = false
                    fill_less_than  = "0s"
                  }
                }
                axes = {
                  soft_min     = 0
                  is_log_scale = false
                }
                legend = {
                  position = "bottom"
                  mode     = "list"
                }
              }
            }
          }
          queries = [
            {
              kind = "time_series"
              spec = {
                name = "A"
                plugin = {
                  builder_query = {
                    kind = "signoz/BuilderQuery"
                    spec = {
                      metrics = {
                        name          = "A"
                        step_interval = "86400"
                        signal        = "metrics"
                        aggregations = [
                          {
                            metric_name       = "cost.daily.usd"
                            time_aggregation  = "max"
                            space_aggregation = "sum"
                          },
                        ]
                        filter = {
                          expression = "cost.basis = 'paid'"
                        }
                        group_by = [
                          {
                            name            = "cost.source"
                            field_context   = "attribute"
                            field_data_type = "string"
                          },
                        ]
                        having = {
                          expression = ""
                        }
                        legend = "{{cost.source}}"
                      }
                    }
                  }
                }
              }
            },
          ]
        }
      }
      "daily_aws_by_service" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "Daily AWS spend by service (USD)"
            description = "UnblendedCost per AWS service per finished day; a missing day means no reported spend."
          }
          links = []
          plugin = {
            time_series_panel = {
              kind = "signoz/TimeSeriesPanel"
              spec = {
                visualization = {
                  time_preference = "last_1_month"
                  fill_spans      = false
                }
                formatting = {
                  unit              = "short"
                  decimal_precision = "2"
                }
                chart_appearance = {
                  line_interpolation = "linear"
                  show_points        = true
                  line_style         = "solid"
                  fill_mode          = "none"
                  span_gaps = {
                    fill_only_below = false
                    fill_less_than  = "0s"
                  }
                }
                axes = {
                  soft_min     = 0
                  is_log_scale = false
                }
                legend = {
                  position = "bottom"
                  mode     = "list"
                }
              }
            }
          }
          queries = [
            {
              kind = "time_series"
              spec = {
                name = "A"
                plugin = {
                  builder_query = {
                    kind = "signoz/BuilderQuery"
                    spec = {
                      metrics = {
                        name          = "A"
                        step_interval = "86400"
                        signal        = "metrics"
                        aggregations = [
                          {
                            metric_name       = "cost.daily.usd"
                            time_aggregation  = "max"
                            space_aggregation = "sum"
                          },
                        ]
                        filter = {
                          expression = "cost.source = 'aws' AND cost.basis = 'paid'"
                        }
                        group_by = [
                          {
                            name            = "cost.service"
                            field_context   = "attribute"
                            field_data_type = "string"
                          },
                        ]
                        having = {
                          expression = ""
                        }
                        legend = "{{cost.service}}"
                      }
                    }
                  }
                }
              }
            },
          ]
        }
      }
      "daily_models" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "Daily model spend by model (USD)"
            description = "Billed OpenCode spend per model: balance-billed provider usage plus the amortised Go subscription line. Go-covered requests carry tokens and are shown separately as allowance usage."
          }
          links = []
          plugin = {
            time_series_panel = {
              kind = "signoz/TimeSeriesPanel"
              spec = {
                visualization = {
                  time_preference = "last_1_month"
                  fill_spans      = false
                }
                formatting = {
                  unit              = "short"
                  decimal_precision = "2"
                }
                chart_appearance = {
                  line_interpolation = "linear"
                  show_points        = true
                  line_style         = "solid"
                  fill_mode          = "none"
                  span_gaps = {
                    fill_only_below = false
                    fill_less_than  = "0s"
                  }
                }
                axes = {
                  soft_min     = 0
                  is_log_scale = false
                }
                legend = {
                  position = "bottom"
                  mode     = "list"
                }
              }
            }
          }
          queries = [
            {
              kind = "time_series"
              spec = {
                name = "A"
                plugin = {
                  builder_query = {
                    kind = "signoz/BuilderQuery"
                    spec = {
                      metrics = {
                        name          = "A"
                        step_interval = "86400"
                        signal        = "metrics"
                        aggregations = [
                          {
                            metric_name       = "cost.daily.usd"
                            time_aggregation  = "max"
                            space_aggregation = "sum"
                          },
                        ]
                        filter = {
                          expression = "cost.source = 'opencode' AND cost.basis = 'paid'"
                        }
                        group_by = [
                          {
                            name            = "cost.model"
                            field_context   = "attribute"
                            field_data_type = "string"
                          },
                        ]
                        having = {
                          expression = ""
                        }
                        legend = "{{cost.model}}"
                      }
                    }
                  }
                }
              }
            },
          ]
        }
      }
      "aws_by_service_table" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "AWS spend by service (USD, last 30 days)"
            description = "Total UnblendedCost per AWS service over the pinned window. The exporter's daily Cost Explorer request is visible as its own small service line."
          }
          links = []
          plugin = {
            table_panel = {
              kind = "signoz/TablePanel"
              spec = {
                formatting = {
                  column_units = {
                    A = "short"
                  }
                  decimal_precision = "2"
                }
                visualization = {
                  time_preference = "last_1_month"
                }
              }
            }
          }
          queries = [
            {
              kind = "scalar"
              spec = {
                name = "A"
                plugin = {
                  builder_query = {
                    kind = "signoz/BuilderQuery"
                    spec = {
                      metrics = {
                        name          = "A"
                        step_interval = "86400"
                        signal        = "metrics"
                        aggregations = [
                          {
                            metric_name       = "cost.daily.usd"
                            time_aggregation  = "max"
                            space_aggregation = "sum"
                            reduce_to         = "sum"
                          },
                        ]
                        filter = {
                          expression = "cost.source = 'aws' AND cost.basis = 'paid'"
                        }
                        group_by = [
                          {
                            name            = "cost.service"
                            field_context   = "attribute"
                            field_data_type = "string"
                          },
                        ]
                        having = {
                          expression = ""
                        }
                        legend = "USD"
                      }
                    }
                  }
                }
              }
            },
          ]
        }
      }
      "models_table" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "Model spend by provider and model (USD, last 30 days)"
            description = "Billed OpenCode spend per provider/model over the pinned window, including the Go subscription line. Go-covered usage is excluded."
          }
          links = []
          plugin = {
            table_panel = {
              kind = "signoz/TablePanel"
              spec = {
                formatting = {
                  column_units = {
                    A = "short"
                  }
                  decimal_precision = "2"
                }
                visualization = {
                  time_preference = "last_1_month"
                }
              }
            }
          }
          queries = [
            {
              kind = "scalar"
              spec = {
                name = "A"
                plugin = {
                  builder_query = {
                    kind = "signoz/BuilderQuery"
                    spec = {
                      metrics = {
                        name          = "A"
                        step_interval = "86400"
                        signal        = "metrics"
                        aggregations = [
                          {
                            metric_name       = "cost.daily.usd"
                            time_aggregation  = "max"
                            space_aggregation = "sum"
                            reduce_to         = "sum"
                          },
                        ]
                        filter = {
                          expression = "cost.source = 'opencode' AND cost.basis = 'paid'"
                        }
                        group_by = [
                          {
                            name            = "cost.provider"
                            field_context   = "attribute"
                            field_data_type = "string"
                          },
                          {
                            name            = "cost.model"
                            field_context   = "attribute"
                            field_data_type = "string"
                          },
                        ]
                        having = {
                          expression = ""
                        }
                        legend = "USD"
                      }
                    }
                  }
                }
              }
            },
          ]
        }
      }
      "tokens_by_type" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "OpenCode tokens per day by type"
            description = "Tokens from the Console usage export, split by input, output, cache read and cache write lifetime. Cache reads usually dominate agent workloads."
          }
          links = []
          plugin = {
            time_series_panel = {
              kind = "signoz/TimeSeriesPanel"
              spec = {
                visualization = {
                  time_preference = "last_1_month"
                  fill_spans      = false
                }
                formatting = {
                  unit              = "short"
                  decimal_precision = "0"
                }
                chart_appearance = {
                  line_interpolation = "linear"
                  show_points        = true
                  line_style         = "solid"
                  fill_mode          = "none"
                  span_gaps = {
                    fill_only_below = false
                    fill_less_than  = "0s"
                  }
                }
                axes = {
                  soft_min     = 0
                  is_log_scale = false
                }
                legend = {
                  position = "bottom"
                  mode     = "list"
                }
              }
            }
          }
          queries = [
            {
              kind = "time_series"
              spec = {
                name = "A"
                plugin = {
                  builder_query = {
                    kind = "signoz/BuilderQuery"
                    spec = {
                      metrics = {
                        name          = "A"
                        step_interval = "86400"
                        signal        = "metrics"
                        aggregations = [
                          {
                            metric_name       = "cost.daily.tokens"
                            time_aggregation  = "max"
                            space_aggregation = "sum"
                          },
                        ]
                        filter = {
                          expression = "cost.source = 'opencode'"
                        }
                        group_by = [
                          {
                            name            = "token.type"
                            field_context   = "attribute"
                            field_data_type = "string"
                          },
                        ]
                        having = {
                          expression = ""
                        }
                        legend = "{{token.type}}"
                      }
                    }
                  }
                }
              }
            },
          ]
        }
      }
      "go_allowance" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "OpenCode Go allowance used (%)"
            description = "Latest percentage of the Go plan's rolling, weekly, and monthly usage limits consumed, from the OpenCode Go usage endpoint. Usage within the plan costs $0 beyond the $10/month subscription; overage falls back to balance if Use balance is enabled."
          }
          links = []
          plugin = {
            table_panel = {
              kind = "signoz/TablePanel"
              spec = {
                formatting = {
                  column_units = {
                    A = "percent"
                  }
                  decimal_precision = 0
                }
                visualization = {
                  time_preference = "last_1_month"
                }
              }
            }
          }
          queries = [
            {
              kind = "scalar"
              spec = {
                name = "A"
                plugin = {
                  builder_query = {
                    kind = "signoz/BuilderQuery"
                    spec = {
                      metrics = {
                        name          = "A"
                        step_interval = "86400"
                        signal        = "metrics"
                        aggregations = [
                          {
                            metric_name       = "cost.go.allowance.percent"
                            time_aggregation  = "latest"
                            space_aggregation = "avg"
                            reduce_to         = "last"
                          },
                        ]
                        filter = {
                          expression = "cost.provider = 'opencode-go'"
                        }
                        group_by = [
                          {
                            name            = "cost.window"
                            field_context   = "attribute"
                            field_data_type = "string"
                          },
                        ]
                        having = {
                          expression = ""
                        }
                        legend = "Percent used"
                      }
                    }
                  }
                }
              }
            },
          ]
        }
      }
      "daily_go_usage" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "Daily OpenCode Go allowance usage (USD, list value)"
            description = "List-price usage that counts against the Go plan allowance, not billed spend. Peak-hour requests count double. Covered usage costs $0 beyond the $10/month subscription; the monthly limit for DeepSeek V4.1 Flash alone on Go is $100."
          }
          links = []
          plugin = {
            time_series_panel = {
              kind = "signoz/TimeSeriesPanel"
              spec = {
                visualization = {
                  time_preference = "last_1_month"
                  fill_spans      = false
                }
                formatting = {
                  unit              = "short"
                  decimal_precision = "2"
                }
                chart_appearance = {
                  line_interpolation = "linear"
                  show_points        = true
                  line_style         = "solid"
                  fill_mode          = "none"
                  span_gaps = {
                    fill_only_below = false
                    fill_less_than  = "0s"
                  }
                }
                axes = {
                  soft_min     = 0
                  is_log_scale = false
                }
                legend = {
                  position = "bottom"
                  mode     = "list"
                }
              }
            }
          }
          queries = [
            {
              kind = "time_series"
              spec = {
                name = "A"
                plugin = {
                  builder_query = {
                    kind = "signoz/BuilderQuery"
                    spec = {
                      metrics = {
                        name          = "A"
                        step_interval = "86400"
                        signal        = "metrics"
                        aggregations = [
                          {
                            metric_name       = "cost.daily.go_usage.usd"
                            time_aggregation  = "max"
                            space_aggregation = "sum"
                          },
                        ]
                        filter = {
                          expression = "cost.source = 'opencode'"
                        }
                        group_by = [
                          {
                            name            = "cost.model"
                            field_context   = "attribute"
                            field_data_type = "string"
                          },
                        ]
                        having = {
                          expression = ""
                        }
                        legend = "{{cost.model}}"
                      }
                    }
                  }
                }
              }
            },
          ]
        }
      }
    }

    layouts = [
      {
        grid = {
          kind = "Grid"
          spec = {
            display = {
              title = "Spend summary"
              collapse = {
                open = true
              }
            }
            items = [
              {
                x      = 0
                y      = 0
                width  = 3
                height = 6
                content = {
                  ref = "#/spec/panels/month_total"
                }
              },
              {
                x      = 3
                y      = 0
                width  = 3
                height = 6
                content = {
                  ref = "#/spec/panels/aws_month_total"
                }
              },
              {
                x      = 6
                y      = 0
                width  = 3
                height = 6
                content = {
                  ref = "#/spec/panels/models_month_total"
                }
              },
              {
                x      = 9
                y      = 0
                width  = 3
                height = 6
                content = {
                  ref = "#/spec/panels/last_month_total"
                }
              },
            ]
          }
        }
      },
      {
        grid = {
          kind = "Grid"
          spec = {
            display = {
              title = "Daily spend"
              collapse = {
                open = true
              }
            }
            items = [
              {
                x      = 0
                y      = 0
                width  = 12
                height = 8
                content = {
                  ref = "#/spec/panels/daily_by_source"
                }
              },
              {
                x      = 0
                y      = 8
                width  = 6
                height = 9
                content = {
                  ref = "#/spec/panels/daily_aws_by_service"
                }
              },
              {
                x      = 6
                y      = 8
                width  = 6
                height = 9
                content = {
                  ref = "#/spec/panels/daily_models"
                }
              },
            ]
          }
        }
      },
      {
        grid = {
          kind = "Grid"
          spec = {
            display = {
              title = "Breakdown (last 30 days)"
              collapse = {
                open = true
              }
            }
            items = [
              {
                x      = 0
                y      = 0
                width  = 6
                height = 9
                content = {
                  ref = "#/spec/panels/aws_by_service_table"
                }
              },
              {
                x      = 6
                y      = 0
                width  = 6
                height = 9
                content = {
                  ref = "#/spec/panels/models_table"
                }
              },
              {
                x      = 0
                y      = 9
                width  = 12
                height = 8
                content = {
                  ref = "#/spec/panels/tokens_by_type"
                }
              },
            ]
          }
        }
      },
      {
        grid = {
          kind = "Grid"
          spec = {
            display = {
              title = "OpenCode Go plan"
              collapse = {
                open = true
              }
            }
            items = [
              {
                x      = 0
                y      = 0
                width  = 4
                height = 9
                content = {
                  ref = "#/spec/panels/go_allowance"
                }
              },
              {
                x      = 4
                y      = 0
                width  = 8
                height = 9
                content = {
                  ref = "#/spec/panels/daily_go_usage"
                }
              },
            ]
          }
        }
      },
    ]
  }
}
