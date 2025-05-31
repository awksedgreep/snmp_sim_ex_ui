defmodule SnmpSimExUi.ErrorRecovery do
  @moduledoc """
  Intelligent error recovery system with automatic retry logic,
  circuit breaker patterns, and failure analysis.
  """

  use GenServer
  require Logger

  alias SnmpSimExUi.{DeviceManager, AlertManager, WebhookManager}
  alias Phoenix.PubSub

  @max_retry_attempts 5
  @initial_backoff 1000
  @max_backoff 60000
  @circuit_breaker_threshold 10
  @circuit_breaker_timeout 300000
  @health_check_interval 30000

  defstruct [
    :operation_id,
    :retry_count,
    :last_error,
    :backoff_delay,
    :status,
    :started_at,
    :next_retry_at
  ]

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def register_operation(operation_type, operation_data, opts \\ []) do
    GenServer.call(__MODULE__, {:register_operation, operation_type, operation_data, opts})
  end

  def retry_operation(operation_id) do
    GenServer.cast(__MODULE__, {:retry_operation, operation_id})
  end

  def get_operation_status(operation_id) do
    GenServer.call(__MODULE__, {:get_operation_status, operation_id})
  end

  def list_failed_operations do
    GenServer.call(__MODULE__, :list_failed_operations)
  end

  def get_recovery_statistics do
    GenServer.call(__MODULE__, :get_recovery_statistics)
  end

  ## GenServer Callbacks

  def init(_opts) do
    # Schedule periodic health checks
    :timer.send_interval(@health_check_interval, :health_check)
    
    state = %{
      operations: %{},
      circuit_breakers: %{},
      statistics: %{
        total_operations: 0,
        successful_recoveries: 0,
        permanent_failures: 0,
        recovery_rate: 0.0
      },
      retry_queue: :queue.new()
    }
    
    {:ok, state}
  end

  def handle_call({:register_operation, operation_type, operation_data, opts}, _from, state) do
    operation_id = generate_operation_id()
    
    operation = %__MODULE__{
      operation_id: operation_id,
      retry_count: 0,
      last_error: nil,
      backoff_delay: @initial_backoff,
      status: "pending",
      started_at: DateTime.utc_now(),
      next_retry_at: nil
    }
    
    # Add operation metadata
    operation_record = %{
      operation: operation,
      type: operation_type,
      data: operation_data,
      opts: opts,
      created_at: DateTime.utc_now()
    }
    
    new_state = %{state | 
      operations: Map.put(state.operations, operation_id, operation_record),
      statistics: %{state.statistics | total_operations: state.statistics.total_operations + 1}
    }
    
    # Immediately attempt the operation
    GenServer.cast(self(), {:execute_operation, operation_id})
    
    {:reply, {:ok, operation_id}, new_state}
  end

  def handle_call({:get_operation_status, operation_id}, _from, state) do
    case Map.get(state.operations, operation_id) do
      nil ->
        {:reply, {:error, "Operation not found"}, state}
      
      operation_record ->
        {:reply, {:ok, operation_record.operation}, state}
    end
  end

  def handle_call(:list_failed_operations, _from, state) do
    failed_ops = state.operations
                 |> Map.values()
                 |> Enum.filter(&(&1.operation.status in ["failed", "retrying"]))
                 |> Enum.map(&format_operation_summary/1)
    
    {:reply, failed_ops, state}
  end

  def handle_call(:get_recovery_statistics, _from, state) do
    {:reply, state.statistics, state}
  end

  def handle_cast({:execute_operation, operation_id}, state) do
    case Map.get(state.operations, operation_id) do
      nil ->
        {:noreply, state}
      
      operation_record ->
        case check_circuit_breaker(operation_record.type, state) do
          {:ok, _} ->
            execute_operation_async(operation_record)
            {:noreply, state}
          
          {:error, :circuit_open} ->
            Logger.warning("Circuit breaker open for #{operation_record.type}, delaying operation #{operation_id}")
            schedule_retry(operation_record, state)
        end
    end
  end

  def handle_cast({:retry_operation, operation_id}, state) do
    case Map.get(state.operations, operation_id) do
      nil ->
        {:noreply, state}
      
      operation_record ->
        if operation_record.operation.retry_count < @max_retry_attempts do
          GenServer.cast(self(), {:execute_operation, operation_id})
        else
          mark_operation_permanently_failed(operation_id, state)
        end
    end
    
    {:noreply, state}
  end

  def handle_cast({:operation_result, operation_id, result}, state) do
    case Map.get(state.operations, operation_id) do
      nil ->
        {:noreply, state}
      
      operation_record ->
        case result do
          {:ok, _data} ->
            # Operation succeeded
            updated_operation = %{operation_record.operation | 
              status: "completed"
            }
            
            updated_record = %{operation_record | operation: updated_operation}
            new_operations = Map.put(state.operations, operation_id, updated_record)
            
            # Update statistics
            new_stats = %{state.statistics | 
              successful_recoveries: state.statistics.successful_recoveries + 1
            }
            
            # Reset circuit breaker for this operation type
            new_circuit_breakers = reset_circuit_breaker(operation_record.type, state.circuit_breakers)
            
            Logger.info("Operation #{operation_id} (#{operation_record.type}) completed successfully")
            
            {:noreply, %{state | 
              operations: new_operations,
              statistics: update_recovery_rate(new_stats),
              circuit_breakers: new_circuit_breakers
            }}
          
          {:error, reason} ->
            # Operation failed, schedule retry
            handle_operation_failure(operation_id, operation_record, reason, state)
        end
    end
  end

  def handle_info(:health_check, state) do
    # Check for operations that need retrying
    now = DateTime.utc_now()
    
    retry_operations = state.operations
                      |> Map.values()
                      |> Enum.filter(fn record ->
                        record.operation.status == "retrying" and
                        record.operation.next_retry_at and
                        DateTime.compare(now, record.operation.next_retry_at) != :lt
                      end)
    
    # Trigger retries
    Enum.each(retry_operations, fn record ->
      GenServer.cast(self(), {:retry_operation, record.operation.operation_id})
    end)
    
    # Clean up old completed operations (older than 24 hours)
    cutoff = DateTime.add(now, -24 * 60 * 60, :second)
    
    cleaned_operations = state.operations
                        |> Enum.reject(fn {_id, record} ->
                          record.operation.status == "completed" and
                          DateTime.compare(record.created_at, cutoff) == :lt
                        end)
                        |> Map.new()
    
    {:noreply, %{state | operations: cleaned_operations}}
  end

  ## Private Functions

  defp execute_operation_async(operation_record) do
    spawn(fn ->
      result = case operation_record.type do
        "device_start" ->
          device_id = operation_record.data.device_id
          DeviceManager.start_device(device_id)
        
        "device_stop" ->
          device_id = operation_record.data.device_id
          DeviceManager.stop_device(device_id)
        
        "device_restart" ->
          device_id = operation_record.data.device_id
          DeviceManager.restart_device(device_id)
        
        "webhook_delivery" ->
          webhook = operation_record.data.webhook
          payload = operation_record.data.payload
          deliver_webhook_with_recovery(webhook, payload)
        
        "alert_notification" ->
          alert = operation_record.data.alert
          AlertManager.send_notification(alert)
        
        "system_health_check" ->
          perform_system_health_check()
        
        _ ->
          {:error, "Unknown operation type: #{operation_record.type}"}
      end
      
      GenServer.cast(__MODULE__, {:operation_result, operation_record.operation.operation_id, result})
    end)
  end

  defp handle_operation_failure(operation_id, operation_record, reason, state) do
    new_retry_count = operation_record.operation.retry_count + 1
    
    if new_retry_count >= @max_retry_attempts do
      # Mark as permanently failed
      updated_operation = %{operation_record.operation | 
        status: "permanently_failed",
        last_error: reason
      }
      
      updated_record = %{operation_record | operation: updated_operation}
      new_operations = Map.put(state.operations, operation_id, updated_record)
      
      # Update statistics
      new_stats = %{state.statistics | 
        permanent_failures: state.statistics.permanent_failures + 1
      }
      
      # Increment circuit breaker failure count
      new_circuit_breakers = increment_circuit_breaker_failures(operation_record.type, state.circuit_breakers)
      
      # Create alert for permanent failure
      AlertManager.create_alert("error", "high", "Operation Permanently Failed", 
        "Operation #{operation_id} (#{operation_record.type}) failed permanently after #{@max_retry_attempts} attempts. Last error: #{inspect(reason)}")
      
      Logger.error("Operation #{operation_id} permanently failed after #{@max_retry_attempts} attempts: #{inspect(reason)}")
      
      {:noreply, %{state | 
        operations: new_operations,
        statistics: update_recovery_rate(new_stats),
        circuit_breakers: new_circuit_breakers
      }}
    else
      # Schedule retry with exponential backoff
      backoff_delay = min(operation_record.operation.backoff_delay * 2, @max_backoff)
      next_retry_at = DateTime.add(DateTime.utc_now(), div(backoff_delay, 1000), :second)
      
      updated_operation = %{operation_record.operation | 
        status: "retrying",
        retry_count: new_retry_count,
        last_error: reason,
        backoff_delay: backoff_delay,
        next_retry_at: next_retry_at
      }
      
      updated_record = %{operation_record | operation: updated_operation}
      new_operations = Map.put(state.operations, operation_id, updated_record)
      
      Logger.warning("Operation #{operation_id} failed (attempt #{new_retry_count}/#{@max_retry_attempts}), retrying in #{div(backoff_delay, 1000)} seconds: #{inspect(reason)}")
      
      {:noreply, %{state | operations: new_operations}}
    end
  end

  defp check_circuit_breaker(operation_type, state) do
    case Map.get(state.circuit_breakers, operation_type) do
      nil ->
        {:ok, :closed}
      
      %{status: :closed} ->
        {:ok, :closed}
      
      %{status: :open, opened_at: opened_at} ->
        if DateTime.diff(DateTime.utc_now(), opened_at, :millisecond) > @circuit_breaker_timeout do
          {:ok, :half_open}
        else
          {:error, :circuit_open}
        end
      
      %{status: :half_open} ->
        {:ok, :half_open}
    end
  end

  defp increment_circuit_breaker_failures(operation_type, circuit_breakers) do
    breaker = Map.get(circuit_breakers, operation_type, %{
      failure_count: 0,
      status: :closed,
      opened_at: nil
    })
    
    new_failure_count = breaker.failure_count + 1
    
    if new_failure_count >= @circuit_breaker_threshold do
      Map.put(circuit_breakers, operation_type, %{
        failure_count: new_failure_count,
        status: :open,
        opened_at: DateTime.utc_now()
      })
    else
      Map.put(circuit_breakers, operation_type, %{breaker | 
        failure_count: new_failure_count
      })
    end
  end

  defp reset_circuit_breaker(operation_type, circuit_breakers) do
    Map.put(circuit_breakers, operation_type, %{
      failure_count: 0,
      status: :closed,
      opened_at: nil
    })
  end

  defp deliver_webhook_with_recovery(webhook, payload) do
    WebhookManager.deliver_webhook(webhook, payload)
  end

  defp perform_system_health_check do
    # Implement system health check logic
    try do
      # Check database connectivity
      SnmpSimExUi.Repo.query!("SELECT 1")
      
      # Check device manager
      DeviceManager.get_system_status()
      
      # Check alert manager
      AlertManager.get_system_health()
      
      {:ok, %{status: "healthy", timestamp: DateTime.utc_now()}}
    rescue
      error ->
        {:error, "Health check failed: #{inspect(error)}"}
    end
  end

  defp mark_operation_permanently_failed(operation_id, state) do
    case Map.get(state.operations, operation_id) do
      nil -> state
      operation_record ->
        updated_operation = %{operation_record.operation | status: "permanently_failed"}
        updated_record = %{operation_record | operation: updated_operation}
        
        %{state | operations: Map.put(state.operations, operation_id, updated_record)}
    end
  end

  defp schedule_retry(operation_record, state) do
    # Add to retry queue for later processing
    new_queue = :queue.in(operation_record.operation.operation_id, state.retry_queue)
    %{state | retry_queue: new_queue}
  end

  defp update_recovery_rate(stats) do
    total_recoverable = stats.successful_recoveries + stats.permanent_failures
    rate = if total_recoverable > 0 do
      (stats.successful_recoveries / total_recoverable * 100) |> Float.round(2)
    else
      0.0
    end
    
    %{stats | recovery_rate: rate}
  end

  defp format_operation_summary(operation_record) do
    %{
      id: operation_record.operation.operation_id,
      type: operation_record.type,
      status: operation_record.operation.status,
      retry_count: operation_record.operation.retry_count,
      last_error: operation_record.operation.last_error,
      started_at: operation_record.operation.started_at,
      next_retry_at: operation_record.operation.next_retry_at
    }
  end

  defp generate_operation_id do
    :crypto.strong_rand_bytes(8) |> Base.encode16(case: :lower)
  end
end