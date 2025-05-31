defmodule SnmpSimExUiWeb.Api.DeviceController do
  use SnmpSimExUiWeb, :controller

  alias SnmpSimExUi.{Device, WalkFile, Repo, DeviceManager}
  import Ecto.Query

  action_fallback SnmpSimExUiWeb.FallbackController

  def index(conn, params) do
    query = from(d in Device, preload: [:walk_file])
    
    # Apply filters
    query = apply_filters(query, params)
    
    # Apply pagination
    page = String.to_integer(params["page"] || "1")
    per_page = min(String.to_integer(params["per_page"] || "50"), 100)
    
    offset = (page - 1) * per_page
    
    devices = query
              |> limit(^per_page)
              |> offset(^offset)
              |> Repo.all()
    
    total_count = Repo.aggregate(from(d in Device), :count)
    
    conn
    |> put_resp_header("x-total-count", "#{total_count}")
    |> put_resp_header("x-page", "#{page}")
    |> put_resp_header("x-per-page", "#{per_page}")
    |> render(:index, devices: devices)
  end

  def show(conn, %{"id" => id}) do
    device = Repo.get!(Device, id) |> Repo.preload([:walk_file])
    render(conn, :show, device: device)
  end

  def create(conn, %{"device" => device_params}) do
    changeset = Device.create_changeset(%Device{}, device_params)
    
    case Repo.insert(changeset) do
      {:ok, device} ->
        device = Repo.preload(device, [:walk_file])
        
        conn
        |> put_status(:created)
        |> render(:show, device: device)
      
      {:error, changeset} ->
        conn
        |> put_status(:unprocessable_entity)
        |> render(:errors, changeset: changeset)
    end
  end

  def update(conn, %{"id" => id, "device" => device_params}) do
    device = Repo.get!(Device, id)
    changeset = Device.changeset(device, device_params)
    
    case Repo.update(changeset) do
      {:ok, device} ->
        device = Repo.preload(device, [:walk_file])
        render(conn, :show, device: device)
      
      {:error, changeset} ->
        conn
        |> put_status(:unprocessable_entity)
        |> render(:errors, changeset: changeset)
    end
  end

  def delete(conn, %{"id" => id}) do
    device = Repo.get!(Device, id)
    
    # Stop device if running
    if device.status in ["running", "starting"] do
      DeviceManager.stop_device(device)
    end
    
    {:ok, _device} = Repo.delete(device)
    
    send_resp(conn, :no_content, "")
  end

  def start(conn, %{"id" => id}) do
    device = Repo.get!(Device, id)
    
    case DeviceManager.start_device(device) do
      {:ok, updated_device} ->
        updated_device = Repo.preload(updated_device, [:walk_file])
        render(conn, :show, device: updated_device)
      
      {:error, reason} ->
        conn
        |> put_status(:unprocessable_entity)
        |> render(:error, message: reason)
    end
  end

  def stop(conn, %{"id" => id}) do
    device = Repo.get!(Device, id)
    
    case DeviceManager.stop_device(device) do
      {:ok, updated_device} ->
        updated_device = Repo.preload(updated_device, [:walk_file])
        render(conn, :show, device: updated_device)
      
      {:error, reason} ->
        conn
        |> put_status(:unprocessable_entity)
        |> render(:error, message: reason)
    end
  end

  def restart(conn, %{"id" => id}) do
    device = Repo.get!(Device, id)
    
    case DeviceManager.restart_device(device) do
      {:ok, updated_device} ->
        updated_device = Repo.preload(updated_device, [:walk_file])
        render(conn, :show, device: updated_device)
      
      {:error, reason} ->
        conn
        |> put_status(:unprocessable_entity)
        |> render(:error, message: reason)
    end
  end

  def bulk_action(conn, %{"action" => action, "device_ids" => device_ids}) do
    devices = Repo.all(from d in Device, where: d.id in ^device_ids)
    
    results = case action do
      "start" ->
        Enum.map(devices, fn device ->
          case DeviceManager.start_device(device) do
            {:ok, _} -> {:ok, device.id}
            {:error, reason} -> {:error, {device.id, reason}}
          end
        end)
      
      "stop" ->
        Enum.map(devices, fn device ->
          case DeviceManager.stop_device(device) do
            {:ok, _} -> {:ok, device.id}
            {:error, reason} -> {:error, {device.id, reason}}
          end
        end)
      
      "restart" ->
        Enum.map(devices, fn device ->
          case DeviceManager.restart_device(device) do
            {:ok, _} -> {:ok, device.id}
            {:error, reason} -> {:error, {device.id, reason}}
          end
        end)
      
      "delete" ->
        Enum.map(devices, fn device ->
          # Stop device first if running
          if device.status in ["running", "starting"] do
            DeviceManager.stop_device(device)
          end
          
          case Repo.delete(device) do
            {:ok, _} -> {:ok, device.id}
            {:error, changeset} -> {:error, {device.id, changeset}}
          end
        end)
      
      _ ->
        [{{:error, "Unknown action: #{action}"}}]
    end
    
    success_count = Enum.count(results, fn {status, _} -> status == :ok end)
    error_count = Enum.count(results, fn {status, _} -> status == :error end)
    
    conn
    |> render(:bulk_result, %{
      action: action,
      total: length(device_ids),
      success: success_count,
      errors: error_count,
      results: results
    })
  end

  def performance_metrics(conn, %{"id" => id}) do
    device = Repo.get!(Device, id)
    
    metrics = device.performance_metrics || %{}
    
    render(conn, :metrics, metrics: metrics)
  end

  def groups(conn, _params) do
    groups = Repo.all(
      from d in Device,
      where: not is_nil(d.group_name),
      group_by: d.group_name,
      select: %{
        name: d.group_name,
        device_count: count(d.id)
      }
    )
    
    render(conn, :groups, groups: groups)
  end

  def group_devices(conn, %{"group_name" => group_name}) do
    devices = Repo.all(
      from d in Device,
      where: d.group_name == ^group_name,
      preload: [:walk_file]
    )
    
    render(conn, :index, devices: devices)
  end

  defp apply_filters(query, params) do
    Enum.reduce(params, query, fn {key, value}, acc_query ->
      case key do
        "status" -> from d in acc_query, where: d.status == ^value
        "device_type" -> from d in acc_query, where: d.device_type == ^value
        "group_name" -> from d in acc_query, where: d.group_name == ^value
        "port" -> from d in acc_query, where: d.port == ^String.to_integer(value)
        "search" -> 
          from d in acc_query, 
          where: ilike(d.name, ^"%#{value}%") or 
                 ilike(d.ip_address, ^"%#{value}%")
        _ -> acc_query
      end
    end)
  end
end