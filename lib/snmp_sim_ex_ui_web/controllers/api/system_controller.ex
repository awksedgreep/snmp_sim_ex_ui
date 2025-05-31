defmodule SnmpSimExUiWeb.Api.SystemController do
  use SnmpSimExUiWeb, :controller

  alias SnmpSimExUi.{Device, WalkFile, Repo, DeviceManager, AlertManager, Scheduler}
  import Ecto.Query

  def status(conn, _params) do
    system_info = %{
      status: "running",
      version: "1.0.0",
      uptime: System.monotonic_time(:second),
      timestamp: DateTime.utc_now()
    }
    
    render(conn, :status, system_info: system_info)
  end

  def statistics(conn, _params) do
    # Device statistics
    total_devices = Repo.aggregate(Device, :count)
    running_devices = Repo.aggregate(from(d in Device, where: d.status == "running"), :count)
    stopped_devices = Repo.aggregate(from(d in Device, where: d.status == "stopped"), :count)
    failed_devices = Repo.aggregate(from(d in Device, where: d.status == "failed"), :count)
    
    # Walk file statistics
    total_walk_files = Repo.aggregate(WalkFile, :count)
    completed_walk_files = Repo.aggregate(from(w in WalkFile, where: w.upload_status == "completed"), :count)
    
    # Device types distribution
    device_types = Repo.all(
      from d in Device,
      group_by: d.device_type,
      select: %{type: d.device_type, count: count(d.id)}
    ) |> Enum.into(%{}, fn %{type: type, count: count} -> {type, count} end)
    
    # Port usage
    used_ports = Repo.all(from d in Device, select: d.port) |> length()
    available_ports = 65535 - used_ports
    
    # Performance aggregation
    devices_with_metrics = Repo.all(
      from d in Device, 
      where: d.status == "running" and not is_nil(d.performance_metrics)
    )
    
    total_rps = devices_with_metrics
                |> Enum.map(&(get_in(&1.performance_metrics, ["requests_per_second"]) || 0))
                |> Enum.sum()
    
    avg_response_time = case devices_with_metrics do
      [] -> 0
      devices -> 
        total_response_time = devices
                              |> Enum.map(&(get_in(&1.performance_metrics, ["avg_response_time"]) || 0))
                              |> Enum.sum()
        Float.round(total_response_time / length(devices), 2)
    end
    
    statistics = %{
      devices: %{
        total: total_devices,
        running: running_devices,
        stopped: stopped_devices,
        failed: failed_devices,
        by_type: device_types
      },
      walk_files: %{
        total: total_walk_files,
        completed: completed_walk_files,
        pending: total_walk_files - completed_walk_files
      },
      performance: %{
        total_requests_per_second: total_rps,
        avg_response_time: avg_response_time,
        active_devices: length(devices_with_metrics)
      },
      resources: %{
        used_ports: used_ports,
        available_ports: available_ports,
        port_utilization: Float.round(used_ports / 65535 * 100, 2)
      },
      timestamp: DateTime.utc_now()
    }
    
    render(conn, :statistics, statistics: statistics)
  end

  def alerts(conn, params) do
    limit = min(String.to_integer(params["limit"] || "50"), 100)
    
    active_alerts = AlertManager.list_active_alerts()
    alert_history = AlertManager.get_alert_history(limit)
    
    render(conn, :alerts, %{
      active_alerts: active_alerts,
      alert_history: alert_history
    })
  end

  def health(conn, _params) do
    # Perform basic health checks
    health_checks = %{
      database: check_database(),
      device_manager: check_device_manager(),
      scheduler: check_scheduler(),
      alert_manager: check_alert_manager()
    }
    
    overall_status = if Enum.all?(health_checks, fn {_service, status} -> status == "healthy" end) do
      "healthy"
    else
      "unhealthy"
    end
    
    health_info = %{
      status: overall_status,
      checks: health_checks,
      timestamp: DateTime.utc_now()
    }
    
    status_code = if overall_status == "healthy", do: 200, else: 503
    
    conn
    |> put_status(status_code)
    |> render(:health, health_info: health_info)
  end

  def metrics(conn, _params) do
    # System metrics
    memory_info = :erlang.memory()
    
    metrics = %{
      system: %{
        processes: :erlang.system_info(:process_count),
        memory: %{
          total: memory_info[:total],
          processes: memory_info[:processes],
          atom: memory_info[:atom],
          binary: memory_info[:binary],
          ets: memory_info[:ets]
        },
        schedulers: :erlang.system_info(:schedulers_online)
      },
      application: %{
        running_devices: DeviceManager.list_running_devices() |> length(),
        scheduled_jobs: Scheduler.list_jobs() |> length(),
        active_alerts: AlertManager.list_active_alerts() |> length()
      },
      timestamp: DateTime.utc_now()
    }
    
    render(conn, :metrics, metrics: metrics)
  end

  def jobs(conn, _params) do
    jobs = Scheduler.list_jobs()
    render(conn, :jobs, jobs: jobs)
  end

  def create_job(conn, %{"job" => job_params}) do
    case Scheduler.schedule_job(job_params) do
      {:ok, job} ->
        conn
        |> put_status(:created)
        |> render(:job, job: job)
      
      {:error, reason} ->
        conn
        |> put_status(:unprocessable_entity)
        |> render(:error, message: reason)
    end
  end

  def cancel_job(conn, %{"id" => job_id}) do
    case Scheduler.cancel_job(job_id) do
      {:ok, job} ->
        render(conn, :job, job: job)
      
      {:error, reason} ->
        conn
        |> put_status(:unprocessable_entity)
        |> render(:error, message: reason)
    end
  end

  defp check_database do
    try do
      Repo.aggregate(Device, :count)
      "healthy"
    rescue
      _ -> "unhealthy"
    end
  end

  defp check_device_manager do
    try do
      case Process.whereis(DeviceManager) do
        nil -> "unhealthy"
        pid when is_pid(pid) -> "healthy"
      end
    rescue
      _ -> "unhealthy"
    end
  end

  defp check_scheduler do
    try do
      case Process.whereis(Scheduler) do
        nil -> "unhealthy"
        pid when is_pid(pid) -> "healthy"
      end
    rescue
      _ -> "unhealthy"
    end
  end

  defp check_alert_manager do
    try do
      case Process.whereis(AlertManager) do
        nil -> "unhealthy"
        pid when is_pid(pid) -> "healthy"
      end
    rescue
      _ -> "unhealthy"
    end
  end
end