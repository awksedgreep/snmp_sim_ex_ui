defmodule SnmpSimExUi.DeviceSimulator do
  @moduledoc """
  A simple SNMP device simulator that responds to SNMP requests.
  This is a lightweight implementation that will be replaced by SNMPSimEx integration.
  """

  use GenServer
  require Logger

  def start_link(config) do
    GenServer.start_link(__MODULE__, config)
  end

  def init(config) do
    Logger.info("Starting device simulator: #{config.name} on port #{config.port}")
    
    state = %{
      name: config.name,
      port: config.port,
      ip_address: config.ip_address,
      community_string: config.community_string,
      device_type: config.device_type,
      walk_data: config.walk_data,
      config: config.config,
      start_time: System.system_time(:second),
      request_count: 0,
      last_request: nil,
      performance_metrics: %{
        requests_per_second: 0,
        avg_response_time: 0,
        error_count: 0,
        uptime_seconds: 0
      }
    }
    
    # Start a UDP socket listener (simplified simulation)
    case :gen_udp.open(config.port, [:binary, {:active, true}, {:ip, {127, 0, 0, 1}}]) do
      {:ok, socket} ->
        state = Map.put(state, :socket, socket)
        
        # Schedule periodic metrics updates
        :timer.send_interval(5000, :update_metrics)
        
        {:ok, state}
      
      {:error, reason} ->
        Logger.error("Failed to open UDP socket on port #{config.port}: #{inspect(reason)}")
        {:stop, reason}
    end
  end

  def handle_info({:udp, _socket, _ip, _port, packet}, state) do
    # Simulate SNMP request processing
    new_state = %{state |
      request_count: state.request_count + 1,
      last_request: DateTime.utc_now()
    }
    
    # Log the request for debugging
    Logger.debug("Device #{state.name} received SNMP request: #{byte_size(packet)} bytes")
    
    # Simulate response time
    Process.sleep(Enum.random(1..50))
    
    {:noreply, new_state}
  end

  def handle_info(:update_metrics, state) do
    current_time = System.system_time(:second)
    uptime = current_time - state.start_time
    
    # Calculate requests per second over the last 5 seconds
    rps = if uptime > 0, do: state.request_count / uptime, else: 0
    
    new_metrics = %{
      requests_per_second: Float.round(rps, 2),
      avg_response_time: Enum.random(10..100), # Simulate variable response times
      error_count: 0, # For now, no errors
      uptime_seconds: uptime
    }
    
    new_state = %{state | performance_metrics: new_metrics}
    
    # Update device performance metrics in database
    update_device_metrics(state.name, new_metrics)
    
    {:noreply, new_state}
  end

  def handle_info({:udp_closed, _socket}, state) do
    Logger.info("UDP socket closed for device #{state.name}")
    {:stop, :normal, state}
  end

  def terminate(reason, state) do
    Logger.info("Stopping device simulator #{state.name}: #{inspect(reason)}")
    
    if Map.has_key?(state, :socket) do
      :gen_udp.close(state.socket)
    end
    
    :ok
  end

  defp update_device_metrics(device_name, metrics) do
    # Update the device's performance metrics in the database
    import Ecto.Query
    alias SnmpSimExUi.{Device, Repo}
    
    case Repo.one(from d in Device, where: d.name == ^device_name) do
      nil ->
        Logger.warning("Device #{device_name} not found for metrics update")
      
      device ->
        changeset = Device.status_changeset(device, %{performance_metrics: metrics})
        
        case Repo.update(changeset) do
          {:ok, _updated_device} -> :ok
          {:error, changeset} -> 
            Logger.error("Failed to update device metrics: #{inspect(changeset.errors)}")
        end
    end
  end
end