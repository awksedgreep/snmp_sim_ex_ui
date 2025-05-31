defmodule SnmpSimExUi.Scheduler do
  @moduledoc """
  Handles scheduled operations for devices using Quantum for cron-like scheduling,
  automated scaling, and workflow execution.
  """

  use Quantum, otp_app: :snmp_sim_ex_ui
  
  require Logger
  alias SnmpSimExUi.{Device, Repo, DeviceManager}
  alias SnmpSimExUi.Scheduler.JobManager
  import Ecto.Query

  @doc """
  Schedule a new job with cron expression
  """
  def schedule_job(job_params) do
    JobManager.create_job(job_params)
  end

  @doc """
  Cancel a scheduled job
  """
  def cancel_job(job_id) do
    JobManager.cancel_job(job_id)
  end

  @doc """
  List all scheduled jobs
  """
  def list_jobs do
    JobManager.list_jobs()
  end

  @doc """
  Get job execution history
  """
  def get_job_history(job_id) do
    JobManager.get_job_history(job_id)
  end

  ## Job Execution Functions

  def execute_start_devices(target, config \\ %{}) do
    Logger.info("Executing start_devices job for target: #{target}")
    
    devices = get_target_devices(target)
    
    results = Enum.map(devices, fn device ->
      case DeviceManager.start_device(device) do
        {:ok, _} -> {:ok, device.name}
        {:error, reason} -> {:error, {device.name, reason}}
      end
    end)
    
    success_count = Enum.count(results, fn {status, _} -> status == :ok end)
    error_count = Enum.count(results, fn {status, _} -> status == :error end)
    
    result = %{
      status: if(error_count == 0, do: "success", else: "partial"),
      message: "Started #{success_count}/#{length(devices)} devices",
      details: results,
      executed_at: DateTime.utc_now()
    }
    
    JobManager.record_execution("start_devices", target, result)
    result
  end

  def execute_stop_devices(target, config \\ %{}) do
    Logger.info("Executing stop_devices job for target: #{target}")
    
    devices = get_target_devices(target)
    
    results = Enum.map(devices, fn device ->
      case DeviceManager.stop_device(device) do
        {:ok, _} -> {:ok, device.name}
        {:error, reason} -> {:error, {device.name, reason}}
      end
    end)
    
    success_count = Enum.count(results, fn {status, _} -> status == :ok end)
    error_count = Enum.count(results, fn {status, _} -> status == :error end)
    
    result = %{
      status: if(error_count == 0, do: "success", else: "partial"),
      message: "Stopped #{success_count}/#{length(devices)} devices",
      details: results,
      executed_at: DateTime.utc_now()
    }
    
    JobManager.record_execution("stop_devices", target, result)
    result
  end

  def execute_restart_devices(target, config \\ %{}) do
    Logger.info("Executing restart_devices job for target: #{target}")
    
    devices = get_target_devices(target)
    
    results = Enum.map(devices, fn device ->
      case DeviceManager.restart_device(device) do
        {:ok, _} -> {:ok, device.name}
        {:error, reason} -> {:error, {device.name, reason}}
      end
    end)
    
    success_count = Enum.count(results, fn {status, _} -> status == :ok end)
    error_count = Enum.count(results, fn {status, _} -> status == :error end)
    
    result = %{
      status: if(error_count == 0, do: "success", else: "partial"),
      message: "Restarted #{success_count}/#{length(devices)} devices",
      details: results,
      executed_at: DateTime.utc_now()
    }
    
    JobManager.record_execution("restart_devices", target, result)
    result
  end

  def execute_scale_group(group_name, config) do
    Logger.info("Executing scale_group job for group: #{group_name}")
    
    target_count = config["target_count"] || config[:target_count]
    current_devices = Repo.all(from d in Device, where: d.group_name == ^group_name)
    current_count = length(current_devices)
    
    result = cond do
      target_count > current_count ->
        # Scale up
        devices_to_create = target_count - current_count
        create_additional_devices(group_name, devices_to_create, config)
        
      target_count < current_count ->
        # Scale down
        devices_to_remove = current_count - target_count
        remove_excess_devices(group_name, devices_to_remove)
        
      true ->
        # No scaling needed
        %{
          status: "success", 
          message: "Group '#{group_name}' already at target size (#{current_count})",
          executed_at: DateTime.utc_now()
        }
    end
    
    JobManager.record_execution("scale_group", group_name, result)
    result
  end

  def execute_health_check(target, config \\ %{}) do
    Logger.info("Executing health_check job for target: #{target}")
    
    devices = get_target_devices(target)
    
    health_results = Enum.map(devices, fn device ->
      case check_device_health(device) do
        {:ok, health_data} -> {:ok, {device.name, health_data}}
        {:error, reason} -> {:error, {device.name, reason}}
      end
    end)
    
    unhealthy_devices = Enum.filter(health_results, fn {status, _} -> status == :error end)
    
    result = %{
      status: if(length(unhealthy_devices) == 0, do: "success", else: "warning"),
      message: "#{length(devices) - length(unhealthy_devices)}/#{length(devices)} devices healthy",
      unhealthy_devices: unhealthy_devices,
      executed_at: DateTime.utc_now()
    }
    
    # Trigger alerts for unhealthy devices
    if length(unhealthy_devices) > 0 do
      SnmpSimExUi.AlertManager.trigger_alert("device_health", %{
        unhealthy_devices: unhealthy_devices,
        total_devices: length(devices)
      })
    end
    
    JobManager.record_execution("health_check", target, result)
    result
  end

  def execute_cleanup(_target, config \\ %{}) do
    Logger.info("Executing cleanup job")
    
    # Clean up failed devices, old logs, etc.
    failed_devices = Repo.all(from d in Device, where: d.status == "failed")
    
    cleanup_results = Enum.map(failed_devices, fn device ->
      case DeviceManager.stop_device(device) do
        {:ok, _} -> 
          # Reset device status
          changeset = Device.status_changeset(device, %{status: "stopped", error_message: nil})
          Repo.update(changeset)
          {:ok, device.name}
        {:error, reason} -> 
          {:error, {device.name, reason}}
      end
    end)
    
    success_count = Enum.count(cleanup_results, fn {status, _} -> status == :ok end)
    
    result = %{
      status: "success",
      message: "Cleaned up #{success_count} failed devices",
      details: cleanup_results,
      executed_at: DateTime.utc_now()
    }
    
    JobManager.record_execution("cleanup", "all", result)
    result
  end

  ## Private Helper Functions

  defp get_target_devices(target) do
    cond do
      target == "all" ->
        Repo.all(Device)
      
      String.starts_with?(target, "group:") ->
        group_name = String.replace_leading(target, "group:", "")
        Repo.all(from d in Device, where: d.group_name == ^group_name)
      
      String.starts_with?(target, "type:") ->
        device_type = String.replace_leading(target, "type:", "")
        Repo.all(from d in Device, where: d.device_type == ^device_type)
      
      String.starts_with?(target, "status:") ->
        status = String.replace_leading(target, "status:", "")
        Repo.all(from d in Device, where: d.status == ^status)
      
      true ->
        # Treat as device name
        case Repo.get_by(Device, name: target) do
          nil -> []
          device -> [device]
        end
    end
  end

  defp check_device_health(device) do
    # Check if device is actually running and responding
    case DeviceManager.get_device_status(device) do
      "running" ->
        # Check performance metrics
        metrics = device.performance_metrics || %{}
        response_time = metrics["avg_response_time"] || 0
        error_count = metrics["error_count"] || 0
        
        cond do
          response_time > 1000 -> {:error, "High response time: #{response_time}ms"}
          error_count > 10 -> {:error, "High error count: #{error_count}"}
          true -> {:ok, %{response_time: response_time, error_count: error_count}}
        end
      
      status ->
        {:error, "Device not running: #{status}"}
    end
  end

  defp create_additional_devices(group_name, count, config) do
    base_name = config["base_name"] || config[:base_name] || group_name
    device_type = config["device_type"] || config[:device_type] || "cable_modem"
    walk_file_id = config["walk_file_id"] || config[:walk_file_id]
    
    # Find available ports
    used_ports = Repo.all(from d in Device, select: d.port) |> MapSet.new()
    start_port = find_available_port_range(used_ports, count)
    
    devices_to_create = 
      Enum.map(0..(count - 1), fn i ->
        %{
          name: "#{base_name}_#{System.system_time(:second)}_#{i + 1}",
          device_type: device_type,
          walk_file_id: walk_file_id,
          port: start_port + i,
          group_name: group_name,
          inserted_at: {:placeholder, :now},
          updated_at: {:placeholder, :now}
        }
      end)
    
    case Repo.insert_all(Device, devices_to_create) do
      {^count, _} ->
        %{
          status: "success",
          message: "Created #{count} devices for group '#{group_name}'",
          executed_at: DateTime.utc_now()
        }
      {created_count, _} ->
        %{
          status: "partial",
          message: "Created only #{created_count}/#{count} devices for group '#{group_name}'",
          executed_at: DateTime.utc_now()
        }
    end
  end

  defp remove_excess_devices(group_name, count) do
    devices_to_remove = Repo.all(
      from d in Device, 
      where: d.group_name == ^group_name and d.status == "stopped",
      limit: ^count,
      order_by: [desc: d.inserted_at]
    )
    
    # Stop any running devices first
    Enum.each(devices_to_remove, fn device ->
      if device.status in ["running", "starting"] do
        DeviceManager.stop_device(device)
      end
    end)
    
    # Delete the devices
    device_ids = Enum.map(devices_to_remove, & &1.id)
    {deleted_count, _} = Repo.delete_all(from d in Device, where: d.id in ^device_ids)
    
    %{
      status: "success",
      message: "Removed #{deleted_count} devices from group '#{group_name}'",
      executed_at: DateTime.utc_now()
    }
  end

  defp find_available_port_range(used_ports, count) do
    # Start from port 10000 and find a contiguous range
    Enum.find(10000..60000, fn start_port ->
      Enum.all?(start_port..(start_port + count - 1), fn port ->
        not MapSet.member?(used_ports, port)
      end)
    end) || 10000
  end
end