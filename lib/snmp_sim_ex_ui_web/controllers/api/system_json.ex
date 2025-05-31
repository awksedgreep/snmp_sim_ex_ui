defmodule SnmpSimExUiWeb.Api.SystemJSON do
  
  @doc """
  Renders system status.
  """
  def status(%{system_info: info}) do
    %{data: info}
  end

  @doc """
  Renders system statistics.
  """
  def statistics(%{statistics: stats}) do
    %{data: stats}
  end

  @doc """
  Renders alerts information.
  """
  def alerts(%{active_alerts: active_alerts, alert_history: history}) do
    %{
      data: %{
        active_alerts: Enum.map(active_alerts, &alert_data/1),
        alert_history: Enum.map(history, &alert_data/1)
      }
    }
  end

  @doc """
  Renders health check results.
  """
  def health(%{health_info: info}) do
    %{data: info}
  end

  @doc """
  Renders system metrics.
  """
  def metrics(%{metrics: metrics}) do
    %{data: metrics}
  end

  @doc """
  Renders scheduled jobs.
  """
  def jobs(%{jobs: jobs}) do
    %{data: Enum.map(jobs, &job_data/1)}
  end

  @doc """
  Renders a single job.
  """
  def job(%{job: job}) do
    %{data: job_data(job)}
  end

  @doc """
  Renders a simple error message.
  """
  def error(%{message: message}) do
    %{error: message}
  end

  defp alert_data(alert) do
    %{
      id: alert.id,
      type: alert.type,
      severity: alert.severity,
      title: alert.title,
      message: alert.message,
      status: alert.status,
      created_at: alert.created_at,
      acknowledged_at: alert.acknowledged_at,
      resolved_at: alert.resolved_at,
      escalation_level: alert.escalation_level
    }
  end

  defp job_data(job) do
    %{
      id: job.id,
      name: job.name,
      type: job.type,
      schedule: job.schedule,
      target: job.target,
      config: job.config,
      status: job.status,
      created_at: job.created_at,
      last_run: job.last_run,
      run_count: job.run_count,
      error_count: job.error_count
    }
  end
end