# Agent Traces dashboard (SigNoz v2 / Perses schema v6).
#
# Managed by Terragrunt. State is isolated per dashboard unit.
#
# The agent build emits a span per tool call (`Tool.execute`) and per model
# turnaround (`LLM.stream`), both carrying `gen_ai.*` attributes. That is what the
# tool and model panels here are built on; before the 2.4.3 image pin those spans
# carried no attributes, so the older panels below could only count and time spans
# by name.
#
# Attributes verified present on live spans (24-hour inventory):
#   gen_ai.tool.name, gen_ai.tool.call.id, gen_ai.agent.name, session.id,
#   gen_ai.request.model, gen_ai.provider.name, gen_ai.conversation.id.
#
# Still not chartable, because the data does not exist:
#   - tool arguments and commands: no release emits them, so `execute` is a name
#     and a duration, not the command line.
#   - per-session aggregates: the builder has no two-stage aggregation, and
#     grouping a time series by `session.id` is forbidden by the cardinality rule.
#     Sessions are shown as a column on the recent-calls table instead.
#   - cost/tokens: the only counters come from shared Strata and carry no
#     per-consumer label.
#
# The tool and model panels filter on `service.name = 'opencode'` alone, so they
# cover the sandbox and any local instance that exports with the same service
# name (it is hardcoded in the binary). `deployment.environment` distinguishes the
# two where it matters.

resource "signoz_dashboard" "agent_traces" {
  schema_version = "v6"
  name           = "agent-traces"
  tags = [
    { key = "tag", value = "homelab" },
    { key = "tag", value = "traces" },
  ]

  spec = {
    display = {
      name        = "Agent Traces"
      description = "What the OpenCode agent is doing: tool calls and their mix, tool and model latency, the newest calls with their session, plus span volume, uncaught failures, error logs and the slowest traces."
    }
    links = []

    variables = []

    panels = {
      "heartbeat" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "Span ingest heartbeat"
            description = "Span count for deployment.environment = agent-sandbox. A no-data state means ingest stopped; zero means the agent was idle."
          }
          links = []
          plugin = {
            number_panel = {
              kind = "signoz/NumberPanel"
              spec = {
                visualization = {
                  time_preference = "global_time"
                }
                formatting = {
                  unit              = "short"
                  decimal_precision = "0"
                }
                thresholds = [
                  {
                    color = "#ef4444"
                    value = 0
                    label = "No activity"
                    unit  = "short"
                  },
                ]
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
                      traces = {
                        name          = "A"
                        step_interval = "60"
                        signal        = "traces"
                        aggregations = [
                          {
                            expression = "count()"
                          },
                        ]
                        filter = {
                          expression = "deployment.environment = 'agent-sandbox'"
                        }
                        having = {
                          expression = ""
                        }
                        legend = "spans"
                      }
                    }
                  }
                }
              }
            },
          ]
        }
      }
      "tool_calls" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "Tool calls in window"
            description = "Tool.execute spans for service.name = opencode. The number that answers 'did it do anything'. Compare with span volume: many spans and zero tool calls means it was thinking or retrying, not acting."
          }
          links = []
          plugin = {
            number_panel = {
              kind = "signoz/NumberPanel"
              spec = {
                visualization = {
                  time_preference = "global_time"
                }
                formatting = {
                  unit              = "short"
                  decimal_precision = "0"
                }
                thresholds = [
                  {
                    color = "#ef4444"
                    value = 0
                    label = "No tool use"
                    unit  = "short"
                  },
                  {
                    color = "#22c55e"
                    value = 1
                    label = "Active"
                    unit  = "short"
                  },
                ]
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
                      traces = {
                        name          = "A"
                        step_interval = "60"
                        signal        = "traces"
                        aggregations = [
                          {
                            expression = "count()"
                          },
                        ]
                        filter = {
                          expression = "service.name = 'opencode' AND name = 'Tool.execute'"
                        }
                        having = {
                          expression = ""
                        }
                        legend = "tool calls"
                      }
                    }
                  }
                }
              }
            },
          ]
        }
      }
      "tool_mix" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "Which tools, over time"
            description = "count() of Tool.execute grouped by gen_ai.tool.name, top 10. This is the 'what is it actually doing' chart: read/grep/execute/edit versus anything unexpected."
          }
          links = []
          plugin = {
            time_series_panel = {
              kind = "signoz/TimeSeriesPanel"
              spec = {
                visualization = {
                  time_preference = "global_time"
                  fill_spans      = true
                }
                formatting = {
                  unit              = "short"
                  decimal_precision = "0"
                }
                chart_appearance = {
                  line_interpolation = "spline"
                  show_points        = false
                  line_style         = "solid"
                  fill_mode          = "solid"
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
                      traces = {
                        name          = "A"
                        step_interval = "60"
                        signal        = "traces"
                        aggregations = [
                          {
                            expression = "count()"
                          },
                        ]
                        filter = {
                          expression = "service.name = 'opencode' AND name = 'Tool.execute'"
                        }
                        group_by = [
                          {
                            name            = "gen_ai.tool.name"
                            field_context   = "attribute"
                            field_data_type = "string"
                          },
                        ]
                        order = [
                          {
                            key = {
                              name = "count()"
                            }
                            direction = "desc"
                          },
                        ]
                        limit = 10
                        having = {
                          expression = ""
                        }
                        legend = "{{gen_ai.tool.name}}"
                      }
                    }
                  }
                }
              }
            },
          ]
        }
      }
      "tool_p95" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "Tool latency p95"
            description = "p95(duration_nano) of Tool.execute by gen_ai.tool.name. A rising p95 on one tool localises the stall: a slow build, a hung test, a fetch that is waiting on the network allowlist."
          }
          links = []
          plugin = {
            time_series_panel = {
              kind = "signoz/TimeSeriesPanel"
              spec = {
                visualization = {
                  time_preference = "global_time"
                  fill_spans      = true
                }
                formatting = {
                  unit              = "ns"
                  decimal_precision = "0"
                }
                chart_appearance = {
                  line_interpolation = "spline"
                  show_points        = false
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
                      traces = {
                        name          = "A"
                        step_interval = "60"
                        signal        = "traces"
                        aggregations = [
                          {
                            expression = "p95(duration_nano)"
                          },
                        ]
                        filter = {
                          expression = "service.name = 'opencode' AND name = 'Tool.execute'"
                        }
                        group_by = [
                          {
                            name            = "gen_ai.tool.name"
                            field_context   = "attribute"
                            field_data_type = "string"
                          },
                        ]
                        order = [
                          {
                            key = {
                              name = "p95(duration_nano)"
                            }
                            direction = "desc"
                          },
                        ]
                        limit = 10
                        having = {
                          expression = ""
                        }
                        legend = "{{gen_ai.tool.name}}"
                      }
                    }
                  }
                }
              }
            },
          ]
        }
      }
      "model_p95" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "Model latency p95"
            description = "p95(duration_nano) of LLM.stream by gen_ai.request.model. Distinguishes 'the agent is slow' from 'the model is slow', which is the first split when a session feels stuck."
          }
          links = []
          plugin = {
            time_series_panel = {
              kind = "signoz/TimeSeriesPanel"
              spec = {
                visualization = {
                  time_preference = "global_time"
                  fill_spans      = true
                }
                formatting = {
                  unit              = "ns"
                  decimal_precision = "0"
                }
                chart_appearance = {
                  line_interpolation = "spline"
                  show_points        = false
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
                      traces = {
                        name          = "A"
                        step_interval = "60"
                        signal        = "traces"
                        aggregations = [
                          {
                            expression = "p95(duration_nano)"
                          },
                        ]
                        filter = {
                          expression = "service.name = 'opencode' AND name = 'LLM.stream'"
                        }
                        group_by = [
                          {
                            name            = "gen_ai.request.model"
                            field_context   = "attribute"
                            field_data_type = "string"
                          },
                        ]
                        order = [
                          {
                            key = {
                              name = "p95(duration_nano)"
                            }
                            direction = "desc"
                          },
                        ]
                        limit = 10
                        having = {
                          expression = ""
                        }
                        legend = "{{gen_ai.request.model}}"
                      }
                    }
                  }
                }
              }
            },
          ]
        }
      }
      "recent_tool_calls" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "Recent tool calls"
            description = "Newest Tool.execute spans with their session and trace, sandbox and local. This is the drill-down: newest first, click a trace to see the turn it belongs to."
          }
          links = []
          plugin = {
            list_panel = {
              kind = "signoz/ListPanel"
              spec = {
                select_fields = [
                  {
                    name            = "timestamp"
                    field_context   = "span"
                    field_data_type = ""
                  },
                  {
                    name            = "gen_ai.tool.name"
                    field_context   = "attribute"
                    field_data_type = "string"
                  },
                  {
                    name            = "session.id"
                    field_context   = "attribute"
                    field_data_type = "string"
                  },
                  {
                    name            = "duration_nano"
                    field_context   = "span"
                    field_data_type = "int64"
                  },
                  {
                    name            = "trace_id"
                    field_context   = "span"
                    field_data_type = "string"
                  },
                ]
              }
            }
          }
          queries = [
            {
              kind = "trace"
              spec = {
                name = "A"
                plugin = {
                  builder_query = {
                    kind = "signoz/BuilderQuery"
                    spec = {
                      traces = {
                        name   = "A"
                        signal = "traces"
                        filter = {
                          expression = "service.name = 'opencode' AND name = 'Tool.execute'"
                        }
                        order = [
                          {
                            key = {
                              name = "timestamp"
                            }
                            direction = "desc"
                          },
                        ]
                        limit = 50
                        select_fields = [
                          {
                            name            = "timestamp"
                            field_context   = "span"
                            field_data_type = ""
                          },
                          {
                            name            = "gen_ai.tool.name"
                            field_context   = "attribute"
                            field_data_type = "string"
                          },
                          {
                            name            = "session.id"
                            field_context   = "attribute"
                            field_data_type = "string"
                          },
                          {
                            name            = "duration_nano"
                            field_context   = "span"
                            field_data_type = "int64"
                          },
                          {
                            name            = "trace_id"
                            field_context   = "span"
                            field_data_type = "string"
                          },
                        ]
                      }
                    }
                  }
                }
              }
            },
          ]
        }
      }
      "span_volume" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "Span volume per minute"
            description = "count() by span name, top 10 in the window"
          }
          links = []
          plugin = {
            time_series_panel = {
              kind = "signoz/TimeSeriesPanel"
              spec = {
                visualization = {
                  time_preference = "global_time"
                  fill_spans      = true
                }
                formatting = {
                  unit              = "short"
                  decimal_precision = "0"
                }
                chart_appearance = {
                  line_interpolation = "spline"
                  show_points        = false
                  line_style         = "solid"
                  fill_mode          = "solid"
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
                      traces = {
                        name          = "A"
                        step_interval = "60"
                        signal        = "traces"
                        aggregations = [
                          {
                            expression = "count()"
                          },
                        ]
                        filter = {
                          expression = "deployment.environment = 'agent-sandbox'"
                        }
                        group_by = [
                          {
                            name            = "name"
                            field_context   = "span"
                            field_data_type = "string"
                          },
                        ]
                        order = [
                          {
                            key = {
                              name = "count()"
                            }
                            direction = "desc"
                          },
                        ]
                        limit = 10
                        having = {
                          expression = ""
                        }
                        legend = "{{name}}"
                      }
                    }
                  }
                }
              }
            },
          ]
        }
      }
      "span_p95" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "p95 duration by span name"
            description = "p95(duration_nano) by span name, top 10 by p95 in the window"
          }
          links = []
          plugin = {
            time_series_panel = {
              kind = "signoz/TimeSeriesPanel"
              spec = {
                visualization = {
                  time_preference = "global_time"
                  fill_spans      = true
                }
                formatting = {
                  unit              = "ns"
                  decimal_precision = "0"
                }
                chart_appearance = {
                  line_interpolation = "spline"
                  show_points        = false
                  line_style         = "solid"
                  fill_mode          = "solid"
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
                      traces = {
                        name          = "A"
                        step_interval = "60"
                        signal        = "traces"
                        aggregations = [
                          {
                            expression = "p95(duration_nano)"
                          },
                        ]
                        filter = {
                          expression = "deployment.environment = 'agent-sandbox'"
                        }
                        group_by = [
                          {
                            name            = "name"
                            field_context   = "span"
                            field_data_type = "string"
                          },
                        ]
                        order = [
                          {
                            key = {
                              name = "p95(duration_nano)"
                            }
                            direction = "desc"
                          },
                        ]
                        limit = 10
                        having = {
                          expression = ""
                        }
                        legend = "{{name}}"
                      }
                    }
                  }
                }
              }
            },
          ]
        }
      }
      "error_rate" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "Uncaught error-span rate by name"
            description = "countIf(has_error = true) / count() per span name, top 10 by volume. Handled tool errors are not included."
          }
          links = []
          plugin = {
            time_series_panel = {
              kind = "signoz/TimeSeriesPanel"
              spec = {
                visualization = {
                  time_preference = "global_time"
                  fill_spans      = true
                }
                formatting = {
                  unit              = "percent"
                  decimal_precision = "2"
                }
                chart_appearance = {
                  line_interpolation = "spline"
                  show_points        = false
                  line_style         = "solid"
                  fill_mode          = "solid"
                  span_gaps = {
                    fill_only_below = false
                    fill_less_than  = "0s"
                  }
                }
                axes = {
                  soft_min     = 0
                  soft_max     = 100
                  is_log_scale = false
                }
                legend = {
                  position = "bottom"
                  mode     = "list"
                }
                thresholds = [
                  {
                    color = "#eab308"
                    value = 1
                    label = "Errors present"
                    unit  = "percent"
                  },
                ]
              }
            }
          }
          queries = [
            {
              kind = "time_series"
              spec = {
                name = "A"
                plugin = {
                  composite_query = {
                    kind = "signoz/CompositeQuery"
                    spec = {
                      queries = [
                        {
                          builder_query = {
                            type = "builder_query"
                            spec = {
                              traces = {
                                name          = "A"
                                step_interval = "60"
                                signal        = "traces"
                                aggregations = [
                                  {
                                    expression = "count()"
                                  },
                                ]
                                filter = {
                                  expression = "deployment.environment = 'agent-sandbox'"
                                }
                                group_by = [
                                  {
                                    name            = "name"
                                    field_context   = "span"
                                    field_data_type = "string"
                                  },
                                ]
                                order = [
                                  {
                                    key = {
                                      name = "count()"
                                    }
                                    direction = "desc"
                                  },
                                ]
                                limit = 10
                                having = {
                                  expression = ""
                                }
                                legend = "total {{name}}"
                              }
                            }
                          }
                        },
                        {
                          builder_query = {
                            type = "builder_query"
                            spec = {
                              traces = {
                                name          = "B"
                                step_interval = "60"
                                signal        = "traces"
                                aggregations = [
                                  {
                                    expression = "countIf(has_error = true)"
                                  },
                                ]
                                filter = {
                                  expression = "deployment.environment = 'agent-sandbox'"
                                }
                                group_by = [
                                  {
                                    name            = "name"
                                    field_context   = "span"
                                    field_data_type = "string"
                                  },
                                ]
                                order = [
                                  {
                                    key = {
                                      name = "countIf(has_error = true)"
                                    }
                                    direction = "desc"
                                  },
                                ]
                                limit = 10
                                having = {
                                  expression = ""
                                }
                                legend = "errors {{name}}"
                              }
                            }
                          }
                        },
                        {
                          builder_formula = {
                            type = "builder_formula"
                            spec = {
                              name       = "C"
                              expression = "B / A * 100"
                              legend     = "{{name}}"
                            }
                          }
                        },
                      ]
                    }
                  }
                }
              }
            },
          ]
        }
      }
      "error_logs" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "Error logs"
            description = "severity ERROR records in agent-sandbox; each record carries trace_id for drill-down"
          }
          links = []
          plugin = {
            list_panel = {
              kind = "signoz/ListPanel"
              spec = {
                select_fields = [
                  {
                    name            = "timestamp"
                    field_context   = "log"
                    field_data_type = ""
                  },
                  {
                    name            = "severity_text"
                    field_context   = "log"
                    field_data_type = "string"
                  },
                  {
                    name            = "body"
                    field_context   = "body"
                    field_data_type = "string"
                  },
                  {
                    name            = "trace_id"
                    field_context   = "log"
                    field_data_type = "string"
                  },
                ]
              }
            }
          }
          queries = [
            {
              kind = "raw"
              spec = {
                name = "A"
                plugin = {
                  builder_query = {
                    kind = "signoz/BuilderQuery"
                    spec = {
                      logs = {
                        name   = "A"
                        signal = "logs"
                        filter = {
                          expression = "k8s.namespace.name = 'agent-sandbox' AND severity_text = 'ERROR'"
                        }
                        order = [
                          {
                            key = {
                              name = "timestamp"
                            }
                            direction = "desc"
                          },
                        ]
                        limit = 50
                        select_fields = [
                          {
                            name            = "timestamp"
                            field_context   = "log"
                            field_data_type = ""
                          },
                          {
                            name            = "severity_text"
                            field_context   = "log"
                            field_data_type = "string"
                          },
                          {
                            name            = "body"
                            field_context   = "body"
                            field_data_type = "string"
                          },
                          {
                            name            = "trace_id"
                            field_context   = "log"
                            field_data_type = "string"
                          },
                        ]
                      }
                    }
                  }
                }
              }
            },
          ]
        }
      }
      "slowest_traces" = {
        kind = "Panel"
        spec = {
          display = {
            name        = "Slowest recent traces"
            description = "Trace spans in agent-sandbox ordered by duration, for one-click drill-down"
          }
          links = []
          plugin = {
            list_panel = {
              kind = "signoz/ListPanel"
              spec = {
                select_fields = [
                  {
                    name            = "timestamp"
                    field_context   = "span"
                    field_data_type = ""
                  },
                  {
                    name            = "name"
                    field_context   = "span"
                    field_data_type = "string"
                  },
                  {
                    name            = "duration_nano"
                    field_context   = "span"
                    field_data_type = "int64"
                  },
                  {
                    name            = "trace_id"
                    field_context   = "span"
                    field_data_type = "string"
                  },
                  {
                    name            = "has_error"
                    field_context   = "span"
                    field_data_type = "bool"
                  },
                ]
              }
            }
          }
          queries = [
            {
              kind = "trace"
              spec = {
                name = "A"
                plugin = {
                  builder_query = {
                    kind = "signoz/BuilderQuery"
                    spec = {
                      traces = {
                        name   = "A"
                        signal = "traces"
                        filter = {
                          expression = "deployment.environment = 'agent-sandbox'"
                        }
                        order = [
                          {
                            key = {
                              name = "duration_nano"
                            }
                            direction = "desc"
                          },
                        ]
                        limit = 20
                        select_fields = [
                          {
                            name            = "timestamp"
                            field_context   = "span"
                            field_data_type = ""
                          },
                          {
                            name            = "name"
                            field_context   = "span"
                            field_data_type = "string"
                          },
                          {
                            name            = "duration_nano"
                            field_context   = "span"
                            field_data_type = "int64"
                          },
                          {
                            name            = "trace_id"
                            field_context   = "span"
                            field_data_type = "string"
                          },
                          {
                            name            = "has_error"
                            field_context   = "span"
                            field_data_type = "bool"
                          },
                        ]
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
              title = "Agent"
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
                  ref = "#/spec/panels/tool_calls"
                }
              },
              {
                x      = 3
                y      = 0
                width  = 3
                height = 6
                content = {
                  ref = "#/spec/panels/heartbeat"
                }
              },
              {
                x      = 6
                y      = 0
                width  = 6
                height = 6
                content = {
                  ref = "#/spec/panels/error_rate"
                }
              },
              {
                x      = 0
                y      = 6
                width  = 6
                height = 8
                content = {
                  ref = "#/spec/panels/tool_mix"
                }
              },
              {
                x      = 6
                y      = 6
                width  = 6
                height = 8
                content = {
                  ref = "#/spec/panels/tool_p95"
                }
              },
              {
                x      = 0
                y      = 14
                width  = 12
                height = 8
                content = {
                  ref = "#/spec/panels/recent_tool_calls"
                }
              },
              {
                x      = 0
                y      = 22
                width  = 6
                height = 7
                content = {
                  ref = "#/spec/panels/model_p95"
                }
              },
              {
                x      = 6
                y      = 22
                width  = 6
                height = 7
                content = {
                  ref = "#/spec/panels/span_p95"
                }
              },
              {
                x      = 0
                y      = 29
                width  = 6
                height = 8
                content = {
                  ref = "#/spec/panels/span_volume"
                }
              },
              {
                x      = 6
                y      = 29
                width  = 6
                height = 8
                content = {
                  ref = "#/spec/panels/error_logs"
                }
              },
              {
                x      = 0
                y      = 37
                width  = 12
                height = 7
                content = {
                  ref = "#/spec/panels/slowest_traces"
                }
              },
            ]
          }
        }
      },
    ]
  }
}
