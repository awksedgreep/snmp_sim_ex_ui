defmodule SnmpSimExUi.AnalyticsEngine do
  @moduledoc """
  Advanced analytics engine for capacity planning, trend analysis,
  and performance insights across the SNMP simulation infrastructure.
  """

  use GenServer
  require Logger

  alias SnmpSimExUi.DeviceManager

  @data_retention_days 90
  @analysis_interval 300_000  # 5 minutes

  defstruct [
    :metric_id,
    :timestamp,
    :device_id,
    :metric_type,
    :value,
    :metadata
  ]

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def record_metric(device_id, metric_type, value, metadata \\ %{}) do
    GenServer.cast(__MODULE__, {:record_metric, device_id, metric_type, value, metadata})
  end

  def get_capacity_insights(timeframe \\ 7) do
    GenServer.call(__MODULE__, {:get_capacity_insights, timeframe})
  end

  def get_performance_trends(device_id, timeframe \\ 24) do
    GenServer.call(__MODULE__, {:get_performance_trends, device_id, timeframe})
  end

  def get_system_analytics do
    GenServer.call(__MODULE__, :get_system_analytics)
  end

  def get_growth_projections(metric_type, timeframe \\ 30) do
    GenServer.call(__MODULE__, {:get_growth_projections, metric_type, timeframe})
  end

  def get_resource_utilization_forecast do
    GenServer.call(__MODULE__, :get_resource_utilization_forecast)
  end

  ## GenServer Callbacks

  def init(_opts) do
    # Schedule periodic analysis
    :timer.send_interval(@analysis_interval, :perform_analysis)
    
    # Schedule daily cleanup
    :timer.send_interval(24 * 60 * 60 * 1000, :cleanup_old_data)
    
    state = %{
      metrics_buffer: [],
      analysis_cache: %{},
      last_analysis: DateTime.utc_now(),
      performance_baselines: %{}
    }
    
    {:ok, state}
  end

  def handle_cast({:record_metric, device_id, metric_type, value, metadata}, state) do
    metric = %__MODULE__{
      metric_id: generate_metric_id(),
      timestamp: DateTime.utc_now(),
      device_id: device_id,
      metric_type: metric_type,
      value: value,
      metadata: metadata
    }
    
    # Add to buffer
    new_buffer = [metric | state.metrics_buffer]
    
    # Flush buffer if it gets too large
    {buffer_to_keep, state_to_update} = if length(new_buffer) > 1000 do
      flush_metrics_to_storage(new_buffer)
      {[], state}
    else
      {new_buffer, state}
    end
    
    {:noreply, %{state_to_update | metrics_buffer: buffer_to_keep}}
  end

  def handle_call({:get_capacity_insights, timeframe}, _from, state) do
    insights = calculate_capacity_insights(timeframe)
    {:reply, insights, state}
  end

  def handle_call({:get_performance_trends, device_id, timeframe}, _from, state) do
    trends = calculate_performance_trends(device_id, timeframe)
    {:reply, trends, state}
  end

  def handle_call(:get_system_analytics, _from, state) do
    analytics = calculate_system_analytics()
    {:reply, analytics, state}
  end

  def handle_call({:get_growth_projections, metric_type, timeframe}, _from, state) do
    projections = calculate_growth_projections(metric_type, timeframe)
    {:reply, projections, state}
  end

  def handle_call(:get_resource_utilization_forecast, _from, state) do
    forecast = calculate_resource_forecast()
    {:reply, forecast, state}
  end

  def handle_info(:perform_analysis, state) do
    # Flush current buffer
    if length(state.metrics_buffer) > 0 do
      flush_metrics_to_storage(state.metrics_buffer)
    end
    
    # Perform analysis
    new_cache = perform_periodic_analysis()
    
    # Update baselines
    new_baselines = update_performance_baselines(state.performance_baselines)
    
    new_state = %{state |
      metrics_buffer: [],
      analysis_cache: new_cache,
      last_analysis: DateTime.utc_now(),
      performance_baselines: new_baselines
    }
    
    {:noreply, new_state}
  end

  def handle_info(:cleanup_old_data, state) do
    cleanup_old_metrics()
    {:noreply, state}
  end

  ## Private Functions

  defp calculate_capacity_insights(timeframe_days) do
    cutoff = DateTime.add(DateTime.utc_now(), -timeframe_days * 24 * 60 * 60, :second)
    
    # Get device utilization metrics
    device_metrics = get_metrics_since(cutoff, ["cpu_usage", "memory_usage", "request_rate"])
    
    # Calculate current utilization
    current_utilization = calculate_current_utilization(device_metrics)
    
    # Identify bottlenecks
    bottlenecks = identify_bottlenecks(device_metrics)
    
    # Calculate capacity headroom
    capacity_headroom = calculate_capacity_headroom(current_utilization)
    
    # Generate scaling recommendations
    scaling_recommendations = generate_scaling_recommendations(current_utilization, bottlenecks)
    
    %{
      timeframe_days: timeframe_days,
      analyzed_at: DateTime.utc_now(),
      current_utilization: current_utilization,
      bottlenecks: bottlenecks,
      capacity_headroom: capacity_headroom,
      scaling_recommendations: scaling_recommendations,
      projected_capacity_exhaustion: calculate_capacity_exhaustion_date(current_utilization)
    }
  end

  defp calculate_performance_trends(device_id, timeframe_hours) do
    cutoff = DateTime.add(DateTime.utc_now(), -timeframe_hours * 60 * 60, :second)
    
    device_metrics = get_device_metrics_since(device_id, cutoff)
    
    # Calculate trend lines for key metrics
    trends = %{
      response_time: calculate_trend(device_metrics, "response_time"),
      throughput: calculate_trend(device_metrics, "throughput"),
      error_rate: calculate_trend(device_metrics, "error_rate"),
      memory_usage: calculate_trend(device_metrics, "memory_usage")
    }
    
    # Detect anomalies
    anomalies = detect_performance_anomalies(device_metrics)
    
    # Calculate performance score
    performance_score = calculate_performance_score(trends, anomalies)
    
    %{
      device_id: device_id,
      timeframe_hours: timeframe_hours,
      trends: trends,
      anomalies: anomalies,
      performance_score: performance_score,
      recommendations: generate_performance_recommendations(trends, anomalies)
    }
  end

  defp calculate_system_analytics do
    # Get overall system metrics
    total_devices = DeviceManager.get_device_count()
    active_devices = DeviceManager.get_active_device_count()
    
    # Calculate system health metrics
    system_health = calculate_system_health()
    
    # Get resource utilization
    resource_usage = calculate_resource_usage()
    
    # Calculate efficiency metrics
    efficiency_metrics = calculate_efficiency_metrics()
    
    %{
      analyzed_at: DateTime.utc_now(),
      device_statistics: %{
        total_devices: total_devices,
        active_devices: active_devices,
        utilization_rate: if(total_devices > 0, do: active_devices / total_devices * 100, else: 0)
      },
      system_health: system_health,
      resource_usage: resource_usage,
      efficiency_metrics: efficiency_metrics,
      performance_summary: calculate_performance_summary()
    }
  end

  defp calculate_growth_projections(metric_type, timeframe_days) do
    cutoff = DateTime.add(DateTime.utc_now(), -timeframe_days * 24 * 60 * 60, :second)
    historical_data = get_metrics_since(cutoff, [metric_type])
    
    # Calculate growth rate using linear regression
    growth_rate = calculate_linear_regression(historical_data)
    
    # Generate projections for next 30, 60, 90 days
    projections = %{
      "30_days" => project_value(growth_rate, 30),
      "60_days" => project_value(growth_rate, 60),
      "90_days" => project_value(growth_rate, 90)
    }
    
    # Calculate confidence intervals
    confidence_intervals = calculate_confidence_intervals(historical_data, growth_rate)
    
    %{
      metric_type: metric_type,
      timeframe_days: timeframe_days,
      growth_rate_per_day: growth_rate,
      projections: projections,
      confidence_intervals: confidence_intervals,
      data_quality: assess_data_quality(historical_data)
    }
  end

  defp calculate_resource_forecast do
    # Get current resource utilization
    current_cpu = get_average_metric("cpu_usage", 24)
    current_memory = get_average_metric("memory_usage", 24)
    current_network = get_average_metric("network_usage", 24)
    
    # Calculate growth trends
    cpu_trend = calculate_growth_projections("cpu_usage", 30)
    memory_trend = calculate_growth_projections("memory_usage", 30)
    network_trend = calculate_growth_projections("network_usage", 30)
    
    # Identify when resources will hit capacity
    cpu_exhaustion = calculate_resource_exhaustion_date(current_cpu, cpu_trend.growth_rate_per_day, 80)
    memory_exhaustion = calculate_resource_exhaustion_date(current_memory, memory_trend.growth_rate_per_day, 85)
    network_exhaustion = calculate_resource_exhaustion_date(current_network, network_trend.growth_rate_per_day, 90)
    
    %{
      forecasted_at: DateTime.utc_now(),
      current_utilization: %{
        cpu: current_cpu,
        memory: current_memory,
        network: current_network
      },
      projected_exhaustion: %{
        cpu: cpu_exhaustion,
        memory: memory_exhaustion,
        network: network_exhaustion
      },
      recommendations: generate_capacity_recommendations(cpu_exhaustion, memory_exhaustion, network_exhaustion)
    }
  end

  # Analytics Helper Functions

  defp calculate_current_utilization(metrics) do
    metrics
    |> Enum.group_by(& &1.metric_type)
    |> Enum.map(fn {type, values} ->
      avg_value = values |> Enum.map(& &1.value) |> Enum.sum() |> div(length(values))
      {type, avg_value}
    end)
    |> Map.new()
  end

  defp identify_bottlenecks(metrics) do
    metrics
    |> Enum.group_by(& &1.device_id)
    |> Enum.filter(fn {_device_id, device_metrics} ->
      cpu_usage = get_latest_metric_value(device_metrics, "cpu_usage")
      memory_usage = get_latest_metric_value(device_metrics, "memory_usage")
      
      cpu_usage > 80 or memory_usage > 85
    end)
    |> Enum.map(fn {device_id, device_metrics} ->
      %{
        device_id: device_id,
        cpu_usage: get_latest_metric_value(device_metrics, "cpu_usage"),
        memory_usage: get_latest_metric_value(device_metrics, "memory_usage"),
        severity: calculate_bottleneck_severity(device_metrics)
      }
    end)
  end

  defp calculate_capacity_headroom(utilization) do
    %{
      cpu: max(0, 100 - Map.get(utilization, "cpu_usage", 0)),
      memory: max(0, 100 - Map.get(utilization, "memory_usage", 0)),
      network: max(0, 100 - Map.get(utilization, "network_usage", 0))
    }
  end

  defp calculate_trend(metrics, metric_type) do
    values = metrics
             |> Enum.filter(&(&1.metric_type == metric_type))
             |> Enum.sort_by(& &1.timestamp, DateTime)
             |> Enum.map(& &1.value)
    
    if length(values) < 2 do
      %{direction: "insufficient_data", slope: 0, correlation: 0}
    else
      slope = calculate_linear_regression(values)
      correlation = calculate_correlation_coefficient(values)
      
      direction = cond do
        slope > 0.1 -> "increasing"
        slope < -0.1 -> "decreasing"
        true -> "stable"
      end
      
      %{direction: direction, slope: slope, correlation: correlation}
    end
  end

  defp detect_performance_anomalies(metrics) do
    # Simple anomaly detection using statistical outliers
    metrics
    |> Enum.group_by(& &1.metric_type)
    |> Enum.flat_map(fn {metric_type, values} ->
      detect_outliers(values, metric_type)
    end)
  end

  defp calculate_performance_score(trends, anomalies) do
    # Calculate a composite performance score (0-100)
    trend_score = calculate_trend_score(trends)
    anomaly_penalty = length(anomalies) * 5
    
    max(0, min(100, trend_score - anomaly_penalty))
  end

  defp calculate_linear_regression(values) when length(values) < 2, do: 0
  defp calculate_linear_regression(values) do
    n = length(values)
    x_values = Enum.to_list(1..n)
    
    x_mean = Enum.sum(x_values) / n
    y_mean = Enum.sum(values) / n
    
    numerator = Enum.zip(x_values, values)
                |> Enum.map(fn {x, y} -> (x - x_mean) * (y - y_mean) end)
                |> Enum.sum()
    
    denominator = x_values
                  |> Enum.map(fn x -> (x - x_mean) * (x - x_mean) end)
                  |> Enum.sum()
    
    if denominator == 0, do: 0, else: numerator / denominator
  end

  # Utility Functions

  defp flush_metrics_to_storage(metrics) do
    # In a real implementation, this would write to database
    Logger.debug("Flushing #{length(metrics)} metrics to storage")
  end

  defp get_metrics_since(cutoff, metric_types) do
    # Mock implementation - in real app would query database
    []
  end

  defp get_device_metrics_since(device_id, cutoff) do
    # Mock implementation - in real app would query database
    []
  end

  defp get_average_metric(metric_type, hours) do
    # Mock implementation - in real app would calculate from database
    :rand.uniform(100)
  end

  defp calculate_system_health do
    %{
      overall_status: "healthy",
      uptime_percentage: 99.5,
      error_rate: 0.1,
      response_time_avg: 45.2
    }
  end

  defp calculate_resource_usage do
    %{
      cpu_avg: 35.2,
      memory_avg: 62.1,
      network_avg: 23.8,
      disk_usage: 15.3
    }
  end

  defp calculate_efficiency_metrics do
    %{
      requests_per_device: 1250.5,
      cost_per_transaction: 0.002,
      resource_efficiency: 87.3
    }
  end

  defp perform_periodic_analysis do
    Logger.info("Performing periodic analytics analysis")
    %{}
  end

  defp update_performance_baselines(baselines) do
    baselines
  end

  defp cleanup_old_metrics do
    cutoff = DateTime.add(DateTime.utc_now(), -@data_retention_days * 24 * 60 * 60, :second)
    Logger.info("Cleaning up metrics older than #{cutoff}")
  end

  defp generate_metric_id do
    :crypto.strong_rand_bytes(8) |> Base.encode16(case: :lower)
  end

  # Additional helper functions would be implemented here...
  defp project_value(growth_rate, days), do: growth_rate * days
  defp calculate_confidence_intervals(_data, _rate), do: %{lower: 0, upper: 100}
  defp assess_data_quality(_data), do: "good"
  defp calculate_capacity_exhaustion_date(_utilization), do: nil
  defp generate_scaling_recommendations(_util, _bottlenecks), do: []
  defp generate_performance_recommendations(_trends, _anomalies), do: []
  defp calculate_performance_summary, do: %{}
  defp get_latest_metric_value(_metrics, _type), do: 50
  defp calculate_bottleneck_severity(_metrics), do: "medium"
  defp detect_outliers(_values, _type), do: []
  defp calculate_trend_score(_trends), do: 85
  defp calculate_correlation_coefficient(_values), do: 0.8
  defp calculate_resource_exhaustion_date(_current, _rate, _threshold), do: nil
  defp generate_capacity_recommendations(_cpu, _mem, _net), do: []
end