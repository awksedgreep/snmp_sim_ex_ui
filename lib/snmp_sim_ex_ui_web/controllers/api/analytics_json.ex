defmodule SnmpSimExUiWeb.Api.AnalyticsJSON do
  def capacity_insights(%{insights: insights}) do
    %{data: insights}
  end

  def performance_trends(%{trends: trends}) do
    %{data: trends}
  end

  def system_analytics(%{analytics: analytics}) do
    %{data: analytics}
  end

  def growth_projections(%{projections: projections}) do
    %{data: projections}
  end

  def resource_forecast(%{forecast: forecast}) do
    %{data: forecast}
  end

  def usage_patterns(%{patterns: patterns}) do
    %{data: patterns}
  end

  def device_usage_patterns(%{patterns: patterns}) do
    %{data: patterns}
  end

  def peak_analysis(%{analysis: analysis}) do
    %{data: analysis}
  end

  def usage_anomalies(%{anomalies: anomalies}) do
    %{data: anomalies}
  end

  def usage_report(%{report: report}) do
    %{data: report}
  end
end