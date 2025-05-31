defmodule SnmpSimExUi.DeviceManager do
  @moduledoc """
  Manages the lifecycle of SNMP simulation devices including starting, stopping,
  and monitoring their status. Integrates with SNMPSimEx for actual device simulation.
  """

  use GenServer
  require Logger

  alias SnmpSimExUi.{Device, Repo}
  alias Phoenix.PubSub

  @topic "device_updates"

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def subscribe do
    PubSub.subscribe(SnmpSimExUiWeb.PubSub, @topic)
  end

  def start_device(device) do
    GenServer.call(__MODULE__, {:start_device, device})
  end

  def stop_device(device) do
    GenServer.call(__MODULE__, {:stop_device, device})
  end

  def restart_device(device) do
    GenServer.call(__MODULE__, {:restart_device, device})
  end

  def get_device_status(device) do
    GenServer.call(__MODULE__, {:get_device_status, device})
  end

  def list_running_devices do
    GenServer.call(__MODULE__, :list_running_devices)
  end

  ## GenServer Callbacks

  def init(_opts) do
    # Track running devices and their PIDs
    state = %{
      running_devices: %{},
      device_pids: %{},
      port_allocations: %{}
    }
    
    # Reset all devices to stopped status on startup
    # Since server restart kills all device processes, no devices are actually running
    reset_all_device_statuses()
    
    # Schedule periodic health checks (every 10 seconds for more responsive monitoring)
    :timer.send_interval(10_000, :health_check)
    
    # Schedule periodic real status verification (every 30 seconds)
    :timer.send_interval(30_000, :verify_real_status)
    
    {:ok, state}
  end

  def handle_call({:start_device, device}, _from, state) do
    case start_device_process(device, state) do
      {:ok, _pid, new_state} ->
        updated_device = update_device_status(device, "running", nil)
        broadcast_status_update(device.id, "running")
        
        {:reply, {:ok, updated_device}, new_state}
      
      {:error, reason} ->
        _updated_device = update_device_status(device, "failed", reason)
        broadcast_status_update(device.id, "failed")
        
        {:reply, {:error, reason}, state}
    end
  end

  def handle_call({:stop_device, device}, _from, state) do
    case stop_device_process(device, state) do
      {:ok, new_state} ->
        updated_device = update_device_status(device, "stopped", nil)
        broadcast_status_update(device.id, "stopped")
        
        {:reply, {:ok, updated_device}, new_state}
      
      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  def handle_call({:restart_device, device}, _from, state) do
    # Stop first, then start
    case stop_device_process(device, state) do
      {:ok, intermediate_state} ->
        case start_device_process(device, intermediate_state) do
          {:ok, _pid, new_state} ->
            updated_device = update_device_status(device, "running", nil)
            broadcast_status_update(device.id, "running")
            
            {:reply, {:ok, updated_device}, new_state}
          
          {:error, reason} ->
            _updated_device = update_device_status(device, "failed", reason)
            broadcast_status_update(device.id, "failed")
            
            {:reply, {:error, reason}, intermediate_state}
        end
      
      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  def handle_call({:get_device_status, device}, _from, state) do
    status = if Map.has_key?(state.running_devices, device.id) do
      "running"
    else
      "stopped"
    end
    
    {:reply, status, state}
  end

  def handle_call(:list_running_devices, _from, state) do
    {:reply, Map.keys(state.running_devices), state}
  end

  def handle_info(:health_check, state) do
    new_state = perform_health_check(state)
    {:noreply, new_state}
  end

  def handle_info(:verify_real_status, state) do
    # Verify actual SNMP connectivity for devices that should be running
    verify_device_connectivity(state)
    {:noreply, state}
  end

  def handle_info({:DOWN, _ref, :process, pid, reason}, state) do
    # Handle device process crash
    case find_device_by_pid(pid, state) do
      {:ok, device_id} ->
        Logger.warning("Device #{device_id} process crashed: #{inspect(reason)}")
        
        device = Repo.get!(Device, device_id)
        update_device_status(device, "failed", "Process crashed: #{inspect(reason)}")
        broadcast_status_update(device_id, "failed")
        
        new_state = remove_device_from_state(device_id, state)
        {:noreply, new_state}
      
      :not_found ->
        {:noreply, state}
    end
  end

  ## Private Functions

  defp start_device_process(device, state) do
    if Map.has_key?(state.running_devices, device.id) do
      {:error, "Device already running"}
    else
      case check_port_availability(device.port, state) do
        :ok ->
          # Update device status to starting
          update_device_status(device, "starting", nil)
          broadcast_status_update(device.id, "starting")
          
          case create_device_simulation(device) do
            {:ok, pid} ->
              # Monitor the process
              Process.monitor(pid)
              
              new_state = %{state |
                running_devices: Map.put(state.running_devices, device.id, %{
                  device: device,
                  pid: pid,
                  started_at: DateTime.utc_now()
                }),
                device_pids: Map.put(state.device_pids, pid, device.id),
                port_allocations: Map.put(state.port_allocations, device.port, device.id)
              }
              
              {:ok, pid, new_state}
            
            {:error, reason} ->
              {:error, reason}
          end
        
        {:error, reason} ->
          {:error, reason}
      end
    end
  end

  defp stop_device_process(device, state) do
    case Map.get(state.running_devices, device.id) do
      nil ->
        {:error, "Device not running"}
      
      %{pid: pid} ->
        # Update status to stopping
        update_device_status(device, "stopping", nil)
        broadcast_status_update(device.id, "stopping")
        
        # Gracefully stop the simulation
        stop_device_simulation(pid)
        
        new_state = remove_device_from_state(device.id, state)
        {:ok, new_state}
    end
  end

  defp create_device_simulation(device) do
    # This would integrate with SNMPSimEx to actually start a device
    # For now, we'll simulate it with a simple GenServer
    
    walk_data = if device.walk_file do
      device.walk_file.parsed_data
    else
      %{oids: []}
    end
    
    device_config = %{
      device_id: device.id,
      name: device.name,
      port: device.port,
      ip_address: device.ip_address,
      community_string: device.community_string,
      device_type: device.device_type,
      walk_data: walk_data,
      config: device.config || %{}
    }
    
    # Start a simple simulation process
    case SNMPSimEx.Device.start_link(device_config) do
      {:ok, pid} ->
        Logger.info("Started device simulation for #{device.name} on port #{device.port}")
        {:ok, pid}
      
      {:error, reason} ->
        Logger.error("Failed to start device simulation: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp stop_device_simulation(pid) do
    try do
      GenServer.stop(pid, :normal, 5000)
    catch
      :exit, _ -> :ok
    end
  end

  defp check_port_availability(port, state) do
    case Map.get(state.port_allocations, port) do
      nil -> :ok
      device_id -> {:error, "Port #{port} already allocated to device #{device_id}"}
    end
  end

  defp update_device_status(device, status, error_message) do
    changes = %{
      status: status,
      error_message: error_message
    }
    
    changes = case status do
      "running" -> Map.put(changes, :last_started_at, DateTime.utc_now())
      "stopped" -> Map.put(changes, :last_stopped_at, DateTime.utc_now())
      _ -> changes
    end
    
    changeset = Device.status_changeset(device, changes)
    
    case Repo.update(changeset) do
      {:ok, updated_device} -> updated_device
      {:error, _changeset} -> device
    end
  end

  defp broadcast_status_update(device_id, status) do
    PubSub.broadcast(SnmpSimExUiWeb.PubSub, @topic, {:device_status_update, device_id, status})
  end

  defp remove_device_from_state(device_id, state) do
    case Map.get(state.running_devices, device_id) do
      nil ->
        state
      
      %{device: device, pid: pid} ->
        %{state |
          running_devices: Map.delete(state.running_devices, device_id),
          device_pids: Map.delete(state.device_pids, pid),
          port_allocations: Map.delete(state.port_allocations, device.port)
        }
    end
  end

  defp find_device_by_pid(pid, state) do
    case Map.get(state.device_pids, pid) do
      nil -> :not_found
      device_id -> {:ok, device_id}
    end
  end

  defp perform_health_check(state) do
    # Check if all running devices are still alive
    alive_devices = 
      Enum.filter(state.running_devices, fn {_device_id, %{pid: pid}} ->
        Process.alive?(pid)
      end)
      |> Enum.into(%{})
    
    # Update state to remove dead processes
    dead_device_ids = Map.keys(state.running_devices) -- Map.keys(alive_devices)
    
    Enum.each(dead_device_ids, fn device_id ->
      device = Repo.get!(Device, device_id)
      update_device_status(device, "failed", "Health check failed")
      broadcast_status_update(device_id, "failed")
    end)
    
    # Clean up state
    new_device_pids = 
      Enum.reduce(dead_device_ids, state.device_pids, fn device_id, acc ->
        case Map.get(state.running_devices, device_id) do
          %{pid: pid} -> Map.delete(acc, pid)
          _ -> acc
        end
      end)
    
    new_port_allocations = 
      Enum.reduce(dead_device_ids, state.port_allocations, fn device_id, acc ->
        case Map.get(state.running_devices, device_id) do
          %{device: %{port: port}} -> Map.delete(acc, port)
          _ -> acc
        end
      end)
    
    %{state |
      running_devices: alive_devices,
      device_pids: new_device_pids,
      port_allocations: new_port_allocations
    }
  end

  defp reset_all_device_statuses do
    # Reset all devices to stopped status since server restart kills all processes
    import Ecto.Query
    
    now = DateTime.utc_now()
    
    from(d in Device, where: d.status in ["running", "starting", "stopping"])
    |> Repo.update_all(
      set: [
        status: "stopped",
        last_stopped_at: now,
        updated_at: now,
        error_message: "Server restarted"
      ]
    )
    
    Logger.info("Reset all device statuses to 'stopped' after server restart")
  end

  defp verify_device_connectivity(state) do
    # Check devices that should be running according to our state
    running_device_ids = Map.keys(state.running_devices)
    
    # Also check devices marked as running in database but not in our state
    import Ecto.Query
    db_running_devices = Repo.all(from d in Device, where: d.status == "running")
    
    # Verify connectivity for all devices that should be running
    all_devices_to_verify = running_device_ids ++ Enum.map(db_running_devices, & &1.id)
                           |> Enum.uniq()
    
    Task.start(fn ->
      Enum.each(all_devices_to_verify, fn device_id ->
        case Repo.get(Device, device_id) do
          nil -> 
            :ok # Device doesn't exist anymore
            
          device ->
            actual_status = check_actual_device_status(device, state)
            current_db_status = device.status
            
            # Update status if there's a mismatch
            case {current_db_status, actual_status} do
              {"running", "running"} -> 
                :ok # Status is correct
                
              {"running", "stopped"} ->
                Logger.warning("Device #{device.id} shows running but is not responsive, marking as failed")
                update_device_status(device, "failed", "Device not responding to connectivity check")
                broadcast_status_update(device.id, "failed")
                
              {"stopped", "running"} ->
                Logger.info("Device #{device.id} shows stopped but is responsive, marking as running")
                update_device_status(device, "running", nil)
                broadcast_status_update(device.id, "running")
                
              _ ->
                :ok # Other combinations are acceptable
            end
        end
      end)
    end)
  end

  defp check_actual_device_status(device, state) do
    # First check if we have it in our running devices state
    case Map.get(state.running_devices, device.id) do
      %{pid: pid} when is_pid(pid) ->
        if Process.alive?(pid) do
          # Process is alive, verify device is actually running via SNMPSimEx.Device
          case check_device_via_genserver(pid) do
            :running -> "running"
            :stopped -> "stopped"
          end
        else
          "stopped"
        end
      _ ->
        # Not in our state, but check if there's a running process somewhere
        # This could happen if state got out of sync
        "stopped"
    end
  end

  defp check_device_via_genserver(device_pid) do
    try do
      case SNMPSimEx.Device.get_info(device_pid) do
        %{uptime: uptime} when is_integer(uptime) and uptime > 0 ->
          :running
        %{uptime: _} ->
          # Uptime exists but is 0 or invalid
          :stopped
        {:error, :noproc} ->
          # Process doesn't exist
          :stopped
        {:error, _reason} ->
          # Other error, consider it stopped
          :stopped
        _ ->
          # Unexpected response format
          :stopped
      end
    rescue
      # Handle any exceptions (like process not responding)
      _ -> :stopped
    catch
      # Handle exits from GenServer calls
      :exit, _ -> :stopped
    end
  end
end