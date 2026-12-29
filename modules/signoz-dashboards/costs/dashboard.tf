# Costs dashboard (SigNoz v2 / Perses schema v6).
#
# Managed by Terragrunt. State is isolated per dashboard unit.
#
# Series are produced by the cost-exporter CronJob in homelab-cluster
# (manifests/cluster/signoz-k8s-infra/cost-exporter-*.yaml):
#
#   cost.daily.usd        daily finished UTC day in USD, attributes:
#                         cost.source (aws|opencode), cost.kind
#                         (service|usage|subscription), cost.currency,
#                         plus cost.service (aws) or cost.provider/cost.model
#   cost.daily.tokens     daily OpenCode tokens by cost.provider/cost.model and
#                         token.type (input|output|cache_read|cache_write_5m|
#                         cache_write_1h)
#   cost.month_to_date.usd and cost.last_month.usd
#                         latest calendar-month totals by cost.source,
#                         timestamped at each exporter run
#
# The exporter republishes the last 30 finished days on every daily run so
# revised AWS costs replace the earlier value. Each day is stored at 00:00 UTC
# of that day; time_aggregation = max collapses the duplicate samples within a
# day bucket. Every panel pins last_1_month because the exporter runs daily and
# the SigNoz global default range is shorter than one day.
#
# AWS costs are Cost Explorer UnblendedCost grouped by SERVICE. Model costs are
# OpenCode Console Usage Export (actual paid credit usage) plus the flat $10/mo
# OpenCode Go subscription amortised over each UTC month's days. Monthly totals
# can differ from the daily bars by today's partial OpenCode usage, which is
# included in the month-to-date summary at the exporter run time.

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
      description = "Spend of everything deployed: AWS Cost Explorer by service and OpenCode model usage by provider/model, with calendar-month totals. Sources update daily from the cost-exporter CronJob."
    }
    links = []

    variables = []

    panels = {
      "month_total" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "This month total (USD)"
            description = "Latest month-to-date total from the exporter: AWS UnblendedCost plus OpenCode Console paid usage and amortised Go subscription."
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
                          expression = ""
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
                          expression = "cost.source = 'aws'"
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
            description = "Latest month-to-date OpenCode model cost: actual Console paid usage plus the $10/mo Go subscription amortised over the month."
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
                          expression = "cost.source = 'opencode'"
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
            description = "Previous calendar month total: AWS UnblendedCost plus OpenCode paid usage plus the full Go subscription fee."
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
                          expression = ""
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
            description = "Finished UTC days: AWS (all services) versus OpenCode model cost (paid usage plus amortised Go subscription)."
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
                          expression = ""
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
                          expression = "cost.source = 'aws'"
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
            description = "OpenCode Console paid usage per model plus the amortised Go subscription line. Free models and Go-included requests carry tokens but zero cost."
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
                          expression = "cost.source = 'aws'"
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
            description = "Total model spend per provider/model over the pinned window, including the Go subscription line."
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
                          expression = "cost.source = 'opencode'"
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
    ]
  }
}
