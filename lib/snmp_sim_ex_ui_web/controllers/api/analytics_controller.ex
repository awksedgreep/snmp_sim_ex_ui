defmodule SnmpSimExUiWeb.Api.AnalyticsController do
  use SnmpSimExUiWeb, :controller
  
  alias SnmpSimExUi.{AnalyticsEngine, UsageAnalyzer}
  
  action_fallback SnmpSimExUiWeb.FallbackController

  def capacity_insights(conn, params) do
    timeframe = Map.get(params, "timeframe", "7") |> String.to_integer()
    insights = AnalyticsEngine.get_capacity_insights(timeframe)
    render(conn, :capacity_insights, insights: insights)
  end

  def performance_trends(conn, %{"device_id" => device_id} = params) do
    timeframe = Map.get(params, "timeframe", "24") |> String.to_integer()
    trends = AnalyticsEngine.get_performance_trends(device_id, timeframe)
    render(conn, :performance_trends, trends: trends)
  end

  def system_analytics(conn, _params) do
    analytics = AnalyticsEngine.get_system_analytics()
    render(conn, :system_analytics, analytics: analytics)
  end

  def growth_projections(conn, %{"metric_type" => metric_type} = params) do
    timeframe = Map.get(params, "timeframe", "30") |> String.to_integer()
    projections = AnalyticsEngine.get_growth_projections(metric_type, timeframe)
    render(conn, :growth_projections, projections: projections)
  end

  def resource_forecast(conn, _params) do
    forecast = AnalyticsEngine.get_resource_utilization_forecast()
    render(conn, :resource_forecast, forecast: forecast)
  end

  def usage_patterns(conn, params) do
    timeframe = Map.get(params, "timeframe", "24") |> String.to_integer()
    patterns = UsageAnalyzer.get_oid_usage_patterns(timeframe)
    render(conn, :usage_patterns, patterns: patterns)
  end

  def device_usage_patterns(conn, %{"device_id" => device_id} = params) do
    timeframe = Map.get(params, "timeframe", "24") |> String.to_integer()
    patterns = UsageAnalyzer.get_device_usage_patterns(device_id, timeframe)
    render(conn, :device_usage_patterns, patterns: patterns)
  end

  def peak_usage_analysis(conn, params) do
    timeframe = Map.get(params, "timeframe", "7") |> String.to_integer()
    analysis = UsageAnalyzer.get_peak_usage_analysis(timeframe)
    render(conn, :peak_analysis, analysis: analysis)
  end

  def usage_anomalies(conn, params) do
    timeframe = Map.get(params, "timeframe", "24") |> String.to_integer()
    anomalies = UsageAnalyzer.get_usage_anomalies(timeframe)
    render(conn, :usage_anomalies, anomalies: anomalies)
  end

  def usage_report(conn, params) do
    timeframe = Map.get(params, "timeframe", "7") |> String.to_integer()
    report = UsageAnalyzer.generate_usage_report(timeframe)
    render(conn, :usage_report, report: report)
  end

  def record_metric(conn, %{"device_id" => device_id, "metric_type" => metric_type, "value" => value} = params) do
    metadata = Map.get(params, "metadata", %{})
    AnalyticsEngine.record_metric(device_id, metric_type, value, metadata)
    
    send_resp(conn, :accepted, "")
  end

  def record_usage(conn, %{"device_id" => device_id, "oid" => oid, "request_type" => request_type} = params) do
    timestamp = case Map.get(params, "timestamp") do
      nil -> nil
      ts when is_binary(ts) -> 
        case DateTime.from_iso8601(ts) do
          {:ok, dt, _} -> dt
          _ -> nil
        end
      _ -> nil
    end
    
    UsageAnalyzer.record_usage(device_id, oid, request_type, timestamp)
    
    send_resp(conn, :accepted, "")
  end
end