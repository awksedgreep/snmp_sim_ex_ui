defmodule SnmpSimExUiWeb.Api.DeviceJSON do
  alias SnmpSimExUi.Device

  @doc """
  Renders a list of devices.
  """
  def index(%{devices: devices}) do
    %{data: for(device <- devices, do: data(device))}
  end

  @doc """
  Renders a single device.
  """
  def show(%{device: device}) do
    %{data: data(device)}
  end

  @doc """
  Renders device validation errors.
  """
  def errors(%{changeset: changeset}) do
    %{errors: Ecto.Changeset.traverse_errors(changeset, &translate_error/1)}
  end

  @doc """
  Renders a simple error message.
  """
  def error(%{message: message}) do
    %{error: message}
  end

  @doc """
  Renders bulk operation results.
  """
  def bulk_result(%{action: action, total: total, success: success, errors: errors, results: results}) do
    %{
      action: action,
      summary: %{
        total: total,
        success: success,
        errors: errors
      },
      results: Enum.map(results, fn
        {:ok, device_id} -> %{device_id: device_id, status: "success"}
        {:error, {device_id, reason}} -> %{device_id: device_id, status: "error", reason: reason}
      end)
    }
  end

  @doc """
  Renders device performance metrics.
  """
  def metrics(%{metrics: metrics}) do
    %{
      data: %{
        requests_per_second: metrics["requests_per_second"] || 0,
        avg_response_time: metrics["avg_response_time"] || 0,
        error_count: metrics["error_count"] || 0,
        uptime_seconds: metrics["uptime_seconds"] || 0,
        last_updated: DateTime.utc_now()
      }
    }
  end

  @doc """
  Renders device groups.
  """
  def groups(%{groups: groups}) do
    %{data: groups}
  end

  defp data(%Device{} = device) do
    %{
      id: device.id,
      name: device.name,
      device_type: device.device_type,
      port: device.port,
      ip_address: device.ip_address,
      community_string: device.community_string,
      device_id: device.device_id,
      mac_address: device.mac_address,
      status: device.status,
      config: device.config,
      tags: device.tags,
      group_name: device.group_name,
      last_started_at: device.last_started_at,
      last_stopped_at: device.last_stopped_at,
      error_message: device.error_message,
      performance_metrics: device.performance_metrics,
      walk_file: walk_file_data(device.walk_file),
      inserted_at: device.inserted_at,
      updated_at: device.updated_at
    }
  end

  defp walk_file_data(nil), do: nil
  defp walk_file_data(walk_file) do
    %{
      id: walk_file.id,
      name: walk_file.name,
      filename: walk_file.filename,
      device_type: walk_file.device_type,
      vendor: walk_file.vendor,
      oid_count: walk_file.oid_count
    }
  end

  defp translate_error({msg, opts}) do
    Enum.reduce(opts, msg, fn {key, value}, acc ->
      String.replace(acc, "%{#{key}}", fn _ -> to_string(value) end)
    end)
  end
end