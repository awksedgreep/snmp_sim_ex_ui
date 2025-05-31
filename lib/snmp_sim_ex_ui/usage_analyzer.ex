defmodule SnmpSimExUi.UsageAnalyzer do
  @moduledoc """
  Analyzes usage patterns across devices, OIDs, and time periods
  to provide insights for optimization and capacity planning.
  """

  use GenServer
  require Logger

  alias SnmpSimExUi.{DeviceManager, AnalyticsEngine}

  @pattern_analysis_interval 3600_000  # 1 hour
  @usage_retention_days 30

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def record_usage(device_id, oid, request_type, timestamp \\ nil) do
    GenServer.cast(__MODULE__, {:record_usage, device_id, oid, request_type, timestamp || DateTime.utc_now()})
  end

  def get_oid_usage_patterns(timeframe \\ 24) do
    GenServer.call(__MODULE__, {:get_oid_patterns, timeframe})
  end

  def get_device_usage_patterns(device_id, timeframe \\ 24) do
    GenServer.call(__MODULE__, {:get_device_patterns, device_id, timeframe})
  end

  def get_peak_usage_analysis(timeframe \\ 7) do
    GenServer.call(__MODULE__, {:get_peak_analysis, timeframe})
  end

  def get_usage_anomalies(timeframe \\ 24) do
    GenServer.call(__MODULE__, {:get_anomalies, timeframe})
  end

  def generate_usage_report(timeframe \\ 7) do
    GenServer.call(__MODULE__, {:generate_report, timeframe})
  end

  ## GenServer Callbacks

  def init(_opts) do
    # Schedule periodic pattern analysis
    :timer.send_interval(@pattern_analysis_interval, :analyze_patterns)
    
    state = %{
      usage_buffer: [],
      oid_patterns: %{},
      device_patterns: %{},
      peak_times: %{},
      last_analysis: DateTime.utc_now()
    }
    
    {:ok, state}
  end

  def handle_cast({:record_usage, device_id, oid, request_type, timestamp}, state) do
    usage_record = %{
      device_id: device_id,
      oid: oid,
      request_type: request_type,
      timestamp: timestamp,
      hour_of_day: timestamp.hour,
      day_of_week: Date.day_of_week(timestamp)
    }
    
    new_buffer = [usage_record | state.usage_buffer]
    
    # Flush buffer if it gets too large
    {buffer_to_keep, updated_state} = if length(new_buffer) > 5000 do
      process_usage_buffer(new_buffer, state)
      {[], state}
    else
      {new_buffer, state}
    end
    
    {:noreply, %{updated_state | usage_buffer: buffer_to_keep}}
  end

  def handle_call({:get_oid_patterns, timeframe}, _from, state) do
    patterns = analyze_oid_usage_patterns(timeframe)
    {:reply, patterns, state}
  end

  def handle_call({:get_device_patterns, device_id, timeframe}, _from, state) do
    patterns = analyze_device_usage_patterns(device_id, timeframe)
    {:reply, patterns, state}
  end

  def handle_call({:get_peak_analysis, timeframe}, _from, state) do
    analysis = analyze_peak_usage(timeframe)
    {:reply, analysis, state}
  end

  def handle_call({:get_anomalies, timeframe}, _from, state) do
    anomalies = detect_usage_anomalies(timeframe)
    {:reply, anomalies, state}
  end

  def handle_call({:generate_report, timeframe}, _from, state) do
    report = generate_comprehensive_usage_report(timeframe)
    {:reply, report, state}
  end

  def handle_info(:analyze_patterns, state) do
    # Process current buffer
    if length(state.usage_buffer) > 0 do
      process_usage_buffer(state.usage_buffer, state)
    end
    
    # Update patterns
    new_oid_patterns = update_oid_patterns(state.oid_patterns)
    new_device_patterns = update_device_patterns(state.device_patterns)
    new_peak_times = update_peak_time_analysis(state.peak_times)
    
    new_state = %{state |
      usage_buffer: [],
      oid_patterns: new_oid_patterns,
      device_patterns: new_device_patterns,
      peak_times: new_peak_times,
      last_analysis: DateTime.utc_now()
    }
    
    {:noreply, new_state}
  end

  ## Analysis Functions

  defp analyze_oid_usage_patterns(timeframe_hours) do
    cutoff = DateTime.add(DateTime.utc_now(), -timeframe_hours * 60 * 60, :second)
    usage_data = get_usage_data_since(cutoff)
    
    # Group by OID and analyze patterns
    oid_analysis = usage_data
                   |> Enum.group_by(& &1.oid)
                   |> Enum.map(fn {oid, records} ->
                     analyze_oid_usage(oid, records)
                   end)
                   |> Enum.sort_by(& &1.total_requests, :desc)
    
    %{
      timeframe_hours: timeframe_hours,
      analyzed_at: DateTime.utc_now(),
      total_oids: length(oid_analysis),
      most_requested_oids: Enum.take(oid_analysis, 20),
      request_distribution: calculate_request_distribution(oid_analysis),
      oid_categories: categorize_oids(oid_analysis)
    }
  end

  defp analyze_device_usage_patterns(device_id, timeframe_hours) do
    cutoff = DateTime.add(DateTime.utc_now(), -timeframe_hours * 60 * 60, :second)
    device_usage = get_device_usage_since(device_id, cutoff)
    
    # Analyze temporal patterns
    hourly_distribution = calculate_hourly_distribution(device_usage)
    daily_distribution = calculate_daily_distribution(device_usage)
    
    # Analyze request types
    request_type_distribution = calculate_request_type_distribution(device_usage)
    
    # Identify peak periods
    peak_periods = identify_peak_periods(device_usage)
    
    # Calculate efficiency metrics
    efficiency_metrics = calculate_device_efficiency(device_usage)
    
    %{
      device_id: device_id,
      timeframe_hours: timeframe_hours,
      total_requests: length(device_usage),
      hourly_distribution: hourly_distribution,
      daily_distribution: daily_distribution,
      request_type_distribution: request_type_distribution,
      peak_periods: peak_periods,
      efficiency_metrics: efficiency_metrics,
      most_requested_oids: get_top_oids_for_device(device_usage)
    }
  end

  defp analyze_peak_usage(timeframe_days) do
    cutoff = DateTime.add(DateTime.utc_now(), -timeframe_days * 24 * 60 * 60, :second)
    usage_data = get_usage_data_since(cutoff)
    
    # Group by hour of day across all days
    hourly_peaks = usage_data
                   |> Enum.group_by(& &1.hour_of_day)
                   |> Enum.map(fn {hour, records} ->
                     {hour, length(records)}
                   end)
                   |> Enum.sort_by(&elem(&1, 1), :desc)
    
    # Group by day of week
    daily_peaks = usage_data
                  |> Enum.group_by(& &1.day_of_week)
                  |> Enum.map(fn {day, records} ->
                    {day_name(day), length(records)}
                  end)
                  |> Enum.sort_by(&elem(&1, 1), :desc)
    
    # Identify sustained peak periods
    sustained_peaks = identify_sustained_peaks(usage_data)
    
    %{
      timeframe_days: timeframe_days,
      analyzed_at: DateTime.utc_now(),
      peak_hours: hourly_peaks,
      peak_days: daily_peaks,
      sustained_peaks: sustained_peaks,
      capacity_recommendations: generate_peak_capacity_recommendations(hourly_peaks, daily_peaks)
    }
  end

  defp detect_usage_anomalies(timeframe_hours) do
    cutoff = DateTime.add(DateTime.utc_now(), -timeframe_hours * 60 * 60, :second)
    usage_data = get_usage_data_since(cutoff)
    
    # Detect unusual spikes in OID requests
    oid_anomalies = detect_oid_anomalies(usage_data)
    
    # Detect unusual device activity patterns
    device_anomalies = detect_device_anomalies(usage_data)
    
    # Detect time-based anomalies
    temporal_anomalies = detect_temporal_anomalies(usage_data)
    
    %{
      timeframe_hours: timeframe_hours,
      detected_at: DateTime.utc_now(),
      oid_anomalies: oid_anomalies,
      device_anomalies: device_anomalies,
      temporal_anomalies: temporal_anomalies,
      total_anomalies: length(oid_anomalies) + length(device_anomalies) + length(temporal_anomalies)
    }
  end

  defp generate_comprehensive_usage_report(timeframe_days) do
    cutoff = DateTime.add(DateTime.utc_now(), -timeframe_days * 24 * 60 * 60, :second)
    
    # Gather all analysis data
    oid_patterns = analyze_oid_usage_patterns(timeframe_days * 24)
    peak_analysis = analyze_peak_usage(timeframe_days)
    anomalies = detect_usage_anomalies(timeframe_days * 24)
    
    # Calculate summary statistics
    summary_stats = calculate_usage_summary(cutoff)
    
    # Generate recommendations
    recommendations = generate_usage_recommendations(oid_patterns, peak_analysis, anomalies)
    
    %{
      report_generated_at: DateTime.utc_now(),
      timeframe_days: timeframe_days,
      summary_statistics: summary_stats,
      oid_usage_patterns: oid_patterns,
      peak_usage_analysis: peak_analysis,
      detected_anomalies: anomalies,
      recommendations: recommendations,
      efficiency_score: calculate_overall_efficiency_score(summary_stats)
    }
  end

  ## Helper Functions

  defp analyze_oid_usage(oid, records) do
    total_requests = length(records)
    request_types = records |> Enum.map(& &1.request_type) |> Enum.frequencies()
    
    # Calculate temporal distribution
    hourly_dist = records |> Enum.map(& &1.hour_of_day) |> Enum.frequencies()
    
    # Calculate requesting devices
    unique_devices = records |> Enum.map(& &1.device_id) |> Enum.uniq() |> length()
    
    %{
      oid: oid,
      total_requests: total_requests,
      unique_devices: unique_devices,
      request_types: request_types,
      hourly_distribution: hourly_dist,
      avg_requests_per_hour: total_requests / 24,
      category: categorize_oid(oid)
    }
  end

  defp calculate_hourly_distribution(usage_records) do
    usage_records
    |> Enum.map(& &1.hour_of_day)
    |> Enum.frequencies()
    |> Enum.sort()
  end

  defp calculate_daily_distribution(usage_records) do
    usage_records
    |> Enum.map(& &1.day_of_week)
    |> Enum.frequencies()
    |> Enum.map(fn {day, count} -> {day_name(day), count} end)
  end

  defp calculate_request_type_distribution(usage_records) do
    usage_records
    |> Enum.map(& &1.request_type)
    |> Enum.frequencies()
  end

  defp identify_peak_periods(usage_records) do
    usage_records
    |> Enum.group_by(fn record -> 
      # Group by hour
      %{record.timestamp | minute: 0, second: 0, microsecond: {0, 0}}
    end)
    |> Enum.map(fn {hour, records} ->
      {hour, length(records)}
    end)
    |> Enum.filter(fn {_hour, count} -> count > average_requests_per_hour(usage_records) * 1.5 end)
    |> Enum.sort_by(&elem(&1, 1), :desc)
  end

  defp calculate_device_efficiency(usage_records) do
    total_requests = length(usage_records)
    unique_oids = usage_records |> Enum.map(& &1.oid) |> Enum.uniq() |> length()
    
    timespan_hours = if length(usage_records) > 0 do
      first = usage_records |> Enum.min_by(& &1.timestamp)
      last = usage_records |> Enum.max_by(& &1.timestamp)
      DateTime.diff(last.timestamp, first.timestamp, :hour) + 1
    else
      1
    end
    
    %{
      requests_per_hour: total_requests / timespan_hours,
      oid_diversity: unique_oids,
      efficiency_ratio: if(unique_oids > 0, do: total_requests / unique_oids, else: 0)
    }
  end

  defp get_top_oids_for_device(usage_records) do
    usage_records
    |> Enum.map(& &1.oid)
    |> Enum.frequencies()
    |> Enum.sort_by(&elem(&1, 1), :desc)
    |> Enum.take(10)
  end

  defp identify_sustained_peaks(usage_data) do
    # Group by 1-hour windows and identify sustained high usage
    usage_data
    |> Enum.group_by(fn record ->
      DateTime.truncate(record.timestamp, :hour)
    end)
    |> Enum.map(fn {hour, records} ->
      {hour, length(records)}
    end)
    |> Enum.chunk_every(3, 1, :discard)  # 3-hour sliding window
    |> Enum.filter(fn chunk ->
      avg_requests = chunk |> Enum.map(&elem(&1, 1)) |> Enum.sum() |> div(3)
      avg_requests > calculate_baseline_requests() * 2
    end)
  end

  defp detect_oid_anomalies(usage_data) do
    oid_frequencies = usage_data
                      |> Enum.map(& &1.oid)
                      |> Enum.frequencies()
    
    if length(Map.keys(oid_frequencies)) > 0 do
      mean_requests = oid_frequencies |> Map.values() |> Enum.sum() |> div(map_size(oid_frequencies))
      std_dev = calculate_standard_deviation(Map.values(oid_frequencies), mean_requests)
      
      oid_frequencies
      |> Enum.filter(fn {_oid, count} ->
        count > mean_requests + (2 * std_dev)  # 2 standard deviations above mean
      end)
      |> Enum.map(fn {oid, count} ->
        %{
          type: "oid_spike",
          oid: oid,
          request_count: count,
          expected_range: {mean_requests - std_dev, mean_requests + std_dev},
          severity: calculate_anomaly_severity(count, mean_requests, std_dev)
        }
      end)
    else
      []
    end
  end

  defp detect_device_anomalies(usage_data) do
    device_frequencies = usage_data
                         |> Enum.map(& &1.device_id)
                         |> Enum.frequencies()
    
    if length(Map.keys(device_frequencies)) > 0 do
      mean_requests = device_frequencies |> Map.values() |> Enum.sum() |> div(map_size(device_frequencies))
      
      device_frequencies
      |> Enum.filter(fn {_device, count} ->
        count > mean_requests * 3  # 3x above average
      end)
      |> Enum.map(fn {device_id, count} ->
        %{
          type: "device_overactivity",
          device_id: device_id,
          request_count: count,
          expected_count: mean_requests,
          severity: if(count > mean_requests * 5, do: "high", else: "medium")
        }
      end)
    else
      []
    end
  end

  defp detect_temporal_anomalies(usage_data) do
    hourly_usage = usage_data
                   |> Enum.group_by(& &1.hour_of_day)
                   |> Enum.map(fn {hour, records} -> {hour, length(records)} end)
                   |> Map.new()
    
    if map_size(hourly_usage) > 0 do
      mean_hourly = hourly_usage |> Map.values() |> Enum.sum() |> div(map_size(hourly_usage))
      
      hourly_usage
      |> Enum.filter(fn {_hour, count} ->
        count < mean_hourly * 0.1 or count > mean_hourly * 3
      end)
      |> Enum.map(fn {hour, count} ->
        anomaly_type = if count < mean_hourly * 0.1, do: "unusual_low", else: "unusual_high"
        
        %{
          type: "temporal_anomaly",
          subtype: anomaly_type,
          hour_of_day: hour,
          request_count: count,
          expected_range: {trunc(mean_hourly * 0.5), trunc(mean_hourly * 2)},
          severity: calculate_temporal_anomaly_severity(count, mean_hourly)
        }
      end)
    else
      []
    end
  end

  # Utility Functions

  defp process_usage_buffer(buffer, _state) do
    Logger.debug("Processing #{length(buffer)} usage records")
    # In a real implementation, this would persist to database
  end

  defp update_oid_patterns(patterns), do: patterns
  defp update_device_patterns(patterns), do: patterns
  defp update_peak_time_analysis(peaks), do: peaks

  defp get_usage_data_since(_cutoff) do
    # Mock implementation - would query database in real app
    []
  end

  defp get_device_usage_since(_device_id, _cutoff) do
    # Mock implementation - would query database in real app
    []
  end

  defp calculate_request_distribution(oid_analysis) do
    total_requests = oid_analysis |> Enum.map(& &1.total_requests) |> Enum.sum()
    
    %{
      total_requests: total_requests,
      top_10_percent: calculate_top_percentage(oid_analysis, 0.1),
      distribution_curve: calculate_distribution_curve(oid_analysis)
    }
  end

  defp categorize_oids(oid_analysis) do
    oid_analysis
    |> Enum.group_by(& &1.category)
    |> Enum.map(fn {category, oids} ->
      {category, %{count: length(oids), total_requests: Enum.sum_by(oids, & &1.total_requests)}}
    end)
    |> Map.new()
  end

  defp categorize_oid(oid) do
    cond do
      String.contains?(oid, "1.3.6.1.2.1.2") -> "interfaces"
      String.contains?(oid, "1.3.6.1.2.1.1") -> "system"
      String.contains?(oid, "1.3.6.1.4.1") -> "enterprise"
      true -> "other"
    end
  end

  defp day_name(1), do: "Monday"
  defp day_name(2), do: "Tuesday"
  defp day_name(3), do: "Wednesday"
  defp day_name(4), do: "Thursday"
  defp day_name(5), do: "Friday"
  defp day_name(6), do: "Saturday"
  defp day_name(7), do: "Sunday"

  defp average_requests_per_hour(usage_records) do
    if length(usage_records) > 0 do
      length(usage_records) / 24
    else
      0
    end
  end

  defp calculate_baseline_requests, do: 100
  defp calculate_standard_deviation(values, mean) do
    if length(values) > 1 do
      variance = values
                 |> Enum.map(fn x -> (x - mean) * (x - mean) end)
                 |> Enum.sum()
                 |> div(length(values))
      
      :math.sqrt(variance)
    else
      0
    end
  end

  defp calculate_anomaly_severity(count, mean, std_dev) do
    deviation_factor = (count - mean) / std_dev
    cond do
      deviation_factor > 3 -> "critical"
      deviation_factor > 2 -> "high"
      deviation_factor > 1 -> "medium"
      true -> "low"
    end
  end

  defp calculate_temporal_anomaly_severity(count, mean) do
    ratio = count / mean
    cond do
      ratio > 5 or ratio < 0.05 -> "critical"
      ratio > 3 or ratio < 0.1 -> "high"
      ratio > 2 or ratio < 0.2 -> "medium"
      true -> "low"
    end
  end

  defp calculate_usage_summary(_cutoff) do
    %{
      total_requests: :rand.uniform(10000),
      unique_devices: :rand.uniform(100),
      unique_oids: :rand.uniform(500),
      peak_hour: :rand.uniform(24) - 1,
      avg_requests_per_device: :rand.uniform(200)
    }
  end

  defp generate_usage_recommendations(_oid_patterns, _peak_analysis, _anomalies) do
    [
      "Consider caching frequently requested OIDs",
      "Optimize polling intervals during peak hours",
      "Investigate anomalous request patterns"
    ]
  end

  defp calculate_overall_efficiency_score(_summary) do
    :rand.uniform(100)
  end

  defp generate_peak_capacity_recommendations(_hourly, _daily) do
    [
      "Scale up resources during peak hours (9-17)",
      "Consider load balancing for high-traffic periods"
    ]
  end

  defp calculate_top_percentage(_analysis, _percentage), do: %{}
  defp calculate_distribution_curve(_analysis), do: []
end