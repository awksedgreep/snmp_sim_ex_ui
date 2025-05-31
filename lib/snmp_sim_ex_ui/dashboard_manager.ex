defmodule SnmpSimExUi.DashboardManager do
  @moduledoc """
  Manages custom dashboard creation, layouts, and widgets.
  Allows users to create personalized views with configurable components.
  """

  use GenServer
  require Logger

  alias SnmpSimExUi.{DeviceManager, AnalyticsEngine, UsageAnalyzer, AlertManager}

  @default_refresh_interval 30_000  # 30 seconds

  defstruct [
    :id,
    :name,
    :description,
    :layout,
    :widgets,
    :settings,
    :user_id,
    :created_at,
    :updated_at
  ]

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def create_dashboard(name, user_id, opts \\ %{}) do
    GenServer.call(__MODULE__, {:create_dashboard, name, user_id, opts})
  end

  def update_dashboard(dashboard_id, updates) do
    GenServer.call(__MODULE__, {:update_dashboard, dashboard_id, updates})
  end

  def delete_dashboard(dashboard_id) do
    GenServer.call(__MODULE__, {:delete_dashboard, dashboard_id})
  end

  def list_dashboards(user_id \\ nil) do
    GenServer.call(__MODULE__, {:list_dashboards, user_id})
  end

  def get_dashboard(dashboard_id) do
    GenServer.call(__MODULE__, {:get_dashboard, dashboard_id})
  end

  def add_widget(dashboard_id, widget_config) do
    GenServer.call(__MODULE__, {:add_widget, dashboard_id, widget_config})
  end

  def update_widget(dashboard_id, widget_id, updates) do
    GenServer.call(__MODULE__, {:update_widget, dashboard_id, widget_id, updates})
  end

  def remove_widget(dashboard_id, widget_id) do
    GenServer.call(__MODULE__, {:remove_widget, dashboard_id, widget_id})
  end

  def get_widget_data(widget_id, widget_type, widget_config) do
    GenServer.call(__MODULE__, {:get_widget_data, widget_id, widget_type, widget_config})
  end

  def get_available_widgets do
    GenServer.call(__MODULE__, :get_available_widgets)
  end

  ## GenServer Callbacks

  def init(_opts) do
    state = %{
      dashboards: %{},
      widget_cache: %{},
      default_dashboards: create_default_dashboards()
    }
    
    {:ok, state}
  end

  def handle_call({:create_dashboard, name, user_id, opts}, _from, state) do
    dashboard_id = generate_dashboard_id()
    
    dashboard = %__MODULE__{
      id: dashboard_id,
      name: name,
      description: Map.get(opts, :description, ""),
      layout: Map.get(opts, :layout, default_layout()),
      widgets: Map.get(opts, :widgets, []),
      settings: Map.get(opts, :settings, default_settings()),
      user_id: user_id,
      created_at: DateTime.utc_now(),
      updated_at: DateTime.utc_now()
    }
    
    new_dashboards = Map.put(state.dashboards, dashboard_id, dashboard)
    new_state = %{state | dashboards: new_dashboards}
    
    Logger.info("Created dashboard: #{name} (#{dashboard_id}) for user #{user_id}")
    
    {:reply, {:ok, dashboard}, new_state}
  end

  def handle_call({:update_dashboard, dashboard_id, updates}, _from, state) do
    case Map.get(state.dashboards, dashboard_id) do
      nil ->
        {:reply, {:error, "Dashboard not found"}, state}
      
      dashboard ->
        updated_dashboard = %{dashboard |
          name: Map.get(updates, :name, dashboard.name),
          description: Map.get(updates, :description, dashboard.description),
          layout: Map.get(updates, :layout, dashboard.layout),
          widgets: Map.get(updates, :widgets, dashboard.widgets),
          settings: Map.get(updates, :settings, dashboard.settings),
          updated_at: DateTime.utc_now()
        }
        
        new_dashboards = Map.put(state.dashboards, dashboard_id, updated_dashboard)
        new_state = %{state | dashboards: new_dashboards}
        
        {:reply, {:ok, updated_dashboard}, new_state}
    end
  end

  def handle_call({:delete_dashboard, dashboard_id}, _from, state) do
    case Map.get(state.dashboards, dashboard_id) do
      nil ->
        {:reply, {:error, "Dashboard not found"}, state}
      
      dashboard ->
        new_dashboards = Map.delete(state.dashboards, dashboard_id)
        new_state = %{state | dashboards: new_dashboards}
        
        Logger.info("Deleted dashboard: #{dashboard.name} (#{dashboard_id})")
        
        {:reply, {:ok, dashboard}, new_state}
    end
  end

  def handle_call({:list_dashboards, user_id}, _from, state) do
    dashboards = case user_id do
      nil -> 
        Map.values(state.dashboards) ++ Map.values(state.default_dashboards)
      user_id ->
        user_dashboards = state.dashboards
                          |> Map.values()
                          |> Enum.filter(&(&1.user_id == user_id))
        
        user_dashboards ++ Map.values(state.default_dashboards)
    end
    
    {:reply, dashboards, state}
  end

  def handle_call({:get_dashboard, dashboard_id}, _from, state) do
    dashboard = Map.get(state.dashboards, dashboard_id) || 
                Map.get(state.default_dashboards, dashboard_id)
    
    case dashboard do
      nil -> {:reply, {:error, "Dashboard not found"}, state}
      dashboard -> {:reply, {:ok, dashboard}, state}
    end
  end

  def handle_call({:add_widget, dashboard_id, widget_config}, _from, state) do
    case Map.get(state.dashboards, dashboard_id) do
      nil ->
        {:reply, {:error, "Dashboard not found"}, state}
      
      dashboard ->
        widget_id = generate_widget_id()
        widget = create_widget(widget_id, widget_config)
        
        updated_widgets = dashboard.widgets ++ [widget]
        updated_dashboard = %{dashboard | 
          widgets: updated_widgets,
          updated_at: DateTime.utc_now()
        }
        
        new_dashboards = Map.put(state.dashboards, dashboard_id, updated_dashboard)
        new_state = %{state | dashboards: new_dashboards}
        
        {:reply, {:ok, widget}, new_state}
    end
  end

  def handle_call({:update_widget, dashboard_id, widget_id, updates}, _from, state) do
    case Map.get(state.dashboards, dashboard_id) do
      nil ->
        {:reply, {:error, "Dashboard not found"}, state}
      
      dashboard ->
        case find_widget(dashboard.widgets, widget_id) do
          nil ->
            {:reply, {:error, "Widget not found"}, state}
          
          widget_index ->
            widget = Enum.at(dashboard.widgets, widget_index)
            updated_widget = update_widget_config(widget, updates)
            
            updated_widgets = List.replace_at(dashboard.widgets, widget_index, updated_widget)
            updated_dashboard = %{dashboard | 
              widgets: updated_widgets,
              updated_at: DateTime.utc_now()
            }
            
            new_dashboards = Map.put(state.dashboards, dashboard_id, updated_dashboard)
            new_state = %{state | dashboards: new_dashboards}
            
            {:reply, {:ok, updated_widget}, new_state}
        end
    end
  end

  def handle_call({:remove_widget, dashboard_id, widget_id}, _from, state) do
    case Map.get(state.dashboards, dashboard_id) do
      nil ->
        {:reply, {:error, "Dashboard not found"}, state}
      
      dashboard ->
        updated_widgets = Enum.reject(dashboard.widgets, &(&1.id == widget_id))
        updated_dashboard = %{dashboard | 
          widgets: updated_widgets,
          updated_at: DateTime.utc_now()
        }
        
        new_dashboards = Map.put(state.dashboards, dashboard_id, updated_dashboard)
        new_state = %{state | dashboards: new_dashboards}
        
        {:reply, {:ok, "Widget removed"}, new_state}
    end
  end

  def handle_call({:get_widget_data, widget_id, widget_type, widget_config}, _from, state) do
    data = fetch_widget_data(widget_type, widget_config)
    
    # Cache the data
    new_cache = Map.put(state.widget_cache, widget_id, %{
      data: data,
      cached_at: DateTime.utc_now()
    })
    
    new_state = %{state | widget_cache: new_cache}
    
    {:reply, data, new_state}
  end

  def handle_call(:get_available_widgets, _from, state) do
    widgets = get_widget_definitions()
    {:reply, widgets, state}
  end

  ## Widget Data Fetchers

  defp fetch_widget_data("device_count", _config) do
    # Get device counts from database since DeviceManager doesn't have count functions
    devices = SnmpSimExUi.Repo.all(SnmpSimExUi.Device)
    total = length(devices)
    active = Enum.count(devices, &(&1.status == "running"))
    inactive = total - active
    
    %{
      total: total,
      active: active,
      inactive: inactive
    }
  end

  defp fetch_widget_data("system_health", _config) do
    analytics = AnalyticsEngine.get_system_analytics()
    Map.get(analytics, :system_health, %{status: "unknown"})
  end

  defp fetch_widget_data("performance_chart", config) do
    timeframe = Map.get(config, "timeframe", 24)
    metric = Map.get(config, "metric", "cpu_usage")
    
    # Generate mock performance data
    now = DateTime.utc_now()
    data_points = for i <- 0..23 do
      timestamp = DateTime.add(now, -(23 - i) * 3600, :second)
      value = :rand.uniform(100)
      %{timestamp: timestamp, value: value}
    end
    
    %{
      metric: metric,
      timeframe: timeframe,
      data_points: data_points
    }
  end

  defp fetch_widget_data("recent_alerts", config) do
    limit = Map.get(config, "limit", 5)
    
    # Get recent alerts (mock data for now)
    alerts = [
      %{
        id: "alert_1",
        title: "High CPU Usage",
        severity: "warning",
        created_at: DateTime.add(DateTime.utc_now(), -3600, :second)
      },
      %{
        id: "alert_2", 
        title: "Device Offline",
        severity: "error",
        created_at: DateTime.add(DateTime.utc_now(), -1800, :second)
      }
    ]
    
    %{alerts: Enum.take(alerts, limit)}
  end

  defp fetch_widget_data("top_devices", config) do
    metric = Map.get(config, "metric", "requests")
    limit = Map.get(config, "limit", 10)
    
    # Get devices from database since DeviceManager doesn't have list_devices/0
    devices = SnmpSimExUi.Repo.all(SnmpSimExUi.Device)
              |> Enum.take(limit)
              |> Enum.map(fn device ->
                %{
                  id: device.id,
                  name: device.name || "Device #{device.id}",
                  value: :rand.uniform(1000),
                  metric: metric
                }
              end)
    
    %{devices: devices, metric: metric}
  end

  defp fetch_widget_data("network_map", _config) do
    %{
      nodes: 5,
      connections: 8,
      health: "good"
    }
  end

  defp fetch_widget_data("usage_stats", config) do
    timeframe = Map.get(config, "timeframe", 24)
    
    patterns = UsageAnalyzer.get_oid_usage_patterns(timeframe)
    total_oids = Map.get(patterns, :total_oids, 0)
    most_requested = Map.get(patterns, :most_requested_oids, [])
    top_oid = case List.first(most_requested) do
      nil -> "N/A"
      oid_data -> Map.get(oid_data, :oid, "N/A")
    end
    
    %{
      total_requests: total_oids * 100,
      unique_oids: total_oids,
      top_oid: top_oid
    }
  end

  defp fetch_widget_data(_widget_type, _config) do
    %{error: "Unknown widget type"}
  end

  ## Widget Definitions

  defp get_widget_definitions do
    [
      %{
        type: "device_count",
        name: "Device Count",
        description: "Shows total, active, and inactive device counts",
        category: "devices",
        size: "small",
        configurable: false
      },
      %{
        type: "system_health",
        name: "System Health",
        description: "Overall system health status",
        category: "system",
        size: "small",
        configurable: false
      },
      %{
        type: "performance_chart",
        name: "Performance Chart", 
        description: "Time-series chart of performance metrics",
        category: "performance",
        size: "large",
        configurable: true,
        config_options: [
          %{name: "metric", type: "select", options: ["cpu_usage", "memory_usage", "requests"]},
          %{name: "timeframe", type: "number", default: 24}
        ]
      },
      %{
        type: "recent_alerts",
        name: "Recent Alerts",
        description: "List of recent system alerts",
        category: "alerts",
        size: "medium",
        configurable: true,
        config_options: [
          %{name: "limit", type: "number", default: 5}
        ]
      },
      %{
        type: "top_devices",
        name: "Top Devices",
        description: "Top devices by selected metric",
        category: "devices",
        size: "medium", 
        configurable: true,
        config_options: [
          %{name: "metric", type: "select", options: ["requests", "cpu_usage", "memory_usage"]},
          %{name: "limit", type: "number", default: 10}
        ]
      },
      %{
        type: "network_map",
        name: "Network Map",
        description: "Visual network topology overview",
        category: "topology",
        size: "large",
        configurable: false
      },
      %{
        type: "usage_stats",
        name: "Usage Statistics",
        description: "SNMP usage patterns and statistics",
        category: "usage",
        size: "medium",
        configurable: true,
        config_options: [
          %{name: "timeframe", type: "number", default: 24}
        ]
      }
    ]
  end

  ## Helper Functions

  defp create_default_dashboards do
    overview_widgets = [
      create_widget("overview_device_count", %{
        type: "device_count",
        position: %{x: 0, y: 0, w: 2, h: 1},
        title: "Devices"
      }),
      create_widget("overview_system_health", %{
        type: "system_health", 
        position: %{x: 2, y: 0, w: 2, h: 1},
        title: "System Health"
      }),
      create_widget("overview_performance", %{
        type: "performance_chart",
        position: %{x: 0, y: 1, w: 4, h: 2},
        title: "Performance Overview",
        config: %{"metric" => "cpu_usage", "timeframe" => 24}
      }),
      create_widget("overview_alerts", %{
        type: "recent_alerts",
        position: %{x: 4, y: 0, w: 2, h: 3},
        title: "Recent Alerts",
        config: %{"limit" => 5}
      })
    ]
    
    overview_dashboard = %__MODULE__{
      id: "default_overview",
      name: "System Overview",
      description: "Default overview dashboard showing key system metrics",
      layout: %{type: "grid", columns: 6, rows: 4},
      widgets: overview_widgets,
      settings: default_settings(),
      user_id: nil,
      created_at: DateTime.utc_now(),
      updated_at: DateTime.utc_now()
    }
    
    %{
      "default_overview" => overview_dashboard
    }
  end

  defp create_widget(widget_id, config) do
    %{
      id: widget_id,
      type: Map.get(config, :type),
      title: Map.get(config, :title, "Widget"),
      position: Map.get(config, :position, %{x: 0, y: 0, w: 2, h: 1}),
      config: Map.get(config, :config, %{}),
      created_at: DateTime.utc_now(),
      updated_at: DateTime.utc_now()
    }
  end

  defp update_widget_config(widget, updates) do
    %{widget |
      title: Map.get(updates, :title, widget.title),
      position: Map.get(updates, :position, widget.position),
      config: Map.get(updates, :config, widget.config),
      updated_at: DateTime.utc_now()
    }
  end

  defp find_widget(widgets, widget_id) do
    Enum.find_index(widgets, &(&1.id == widget_id))
  end

  defp default_layout do
    %{
      type: "grid",
      columns: 6,
      rows: 4,
      gap: 16,
      padding: 16
    }
  end

  defp default_settings do
    %{
      refresh_interval: @default_refresh_interval,
      auto_refresh: true,
      theme: "light",
      show_titles: true,
      compact_mode: false
    }
  end

  defp generate_dashboard_id do
    :crypto.strong_rand_bytes(8) |> Base.encode16(case: :lower)
  end

  defp generate_widget_id do
    :crypto.strong_rand_bytes(6) |> Base.encode16(case: :lower)
  end
end