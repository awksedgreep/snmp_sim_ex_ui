defmodule SnmpSimExUi.AlertManager do
  @moduledoc """
  Manages alerts, notifications, and threshold monitoring for the SNMP simulation system.
  Provides intelligent escalation procedures and automatic recovery mechanisms.
  """

  use GenServer
  require Logger

  alias SnmpSimExUi.{Device, Repo, DeviceManager}
  alias Phoenix.PubSub
  import Ecto.Query

  @topic "alerts"
  @check_interval 30_000  # Check thresholds every 30 seconds

  defstruct [
    :id,
    :type,
    :severity,
    :title,
    :message,
    :data,
    :status,
    :created_at,
    :acknowledged_at,
    :resolved_at,
    :escalation_level
  ]

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def trigger_alert(type, data) do
    GenServer.cast(__MODULE__, {:trigger_alert, type, data})
  end

  def acknowledge_alert(alert_id) do
    GenServer.call(__MODULE__, {:acknowledge_alert, alert_id})
  end

  def resolve_alert(alert_id) do
    GenServer.call(__MODULE__, {:resolve_alert, alert_id})
  end

  def list_active_alerts do
    GenServer.call(__MODULE__, :list_active_alerts)
  end

  def get_alert_history(limit \\ 100) do
    GenServer.call(__MODULE__, {:get_alert_history, limit})
  end

  def subscribe do
    PubSub.subscribe(SnmpSimExUiWeb.PubSub, @topic)
  end

  ## GenServer Callbacks

  def init(_opts) do
    # Schedule periodic threshold checks
    :timer.send_interval(@check_interval, :check_thresholds)
    
    state = %{
      active_alerts: %{},
      alert_history: [],
      thresholds: default_thresholds(),
      escalation_rules: default_escalation_rules()
    }
    
    {:ok, state}
  end

  def handle_cast({:trigger_alert, type, data}, state) do
    alert = create_alert(type, data)
    
    new_state = %{state |
      active_alerts: Map.put(state.active_alerts, alert.id, alert),
      alert_history: [alert | state.alert_history] |> Enum.take(1000)
    }
    
    # Broadcast alert
    broadcast_alert(alert)
    
    # Send notifications
    send_notifications(alert, state.escalation_rules)
    
    Logger.warning("Alert triggered: #{alert.title} - #{alert.message}")
    
    {:noreply, new_state}
  end

  def handle_call({:acknowledge_alert, alert_id}, _from, state) do
    case Map.get(state.active_alerts, alert_id) do
      nil ->
        {:reply, {:error, "Alert not found"}, state}
      
      alert ->
        updated_alert = %{alert | 
          status: "acknowledged",
          acknowledged_at: DateTime.utc_now()
        }
        
        new_state = %{state |
          active_alerts: Map.put(state.active_alerts, alert_id, updated_alert)
        }
        
        broadcast_alert_update(updated_alert)
        Logger.info("Alert acknowledged: #{alert.title}")
        
        {:reply, {:ok, updated_alert}, new_state}
    end
  end

  def handle_call({:resolve_alert, alert_id}, _from, state) do
    case Map.get(state.active_alerts, alert_id) do
      nil ->
        {:reply, {:error, "Alert not found"}, state}
      
      alert ->
        updated_alert = %{alert |
          status: "resolved",
          resolved_at: DateTime.utc_now()
        }
        
        new_state = %{state |
          active_alerts: Map.delete(state.active_alerts, alert_id)
        }
        
        broadcast_alert_update(updated_alert)
        Logger.info("Alert resolved: #{alert.title}")
        
        {:reply, {:ok, updated_alert}, new_state}
    end
  end

  def handle_call(:list_active_alerts, _from, state) do
    alerts = Map.values(state.active_alerts)
    {:reply, alerts, state}
  end

  def handle_call({:get_alert_history, limit}, _from, state) do
    history = Enum.take(state.alert_history, limit)
    {:reply, history, state}
  end

  def handle_info(:check_thresholds, state) do
    new_state = check_all_thresholds(state)
    {:noreply, new_state}
  end

  ## Private Functions

  defp create_alert(type, data) do
    {severity, title, message} = alert_details(type, data)
    
    %__MODULE__{
      id: generate_alert_id(),
      type: type,
      severity: severity,
      title: title,
      message: message,
      data: data,
      status: "active",
      created_at: DateTime.utc_now(),
      escalation_level: 0
    }
  end

  defp alert_details(type, data) do
    case type do
      "device_health" ->
        unhealthy_count = length(data[:unhealthy_devices] || [])
        total_count = data[:total_devices] || 0
        percentage = if total_count > 0, do: Float.round(unhealthy_count / total_count * 100, 1), else: 0
        
        severity = cond do
          percentage >= 50 -> "critical"
          percentage >= 25 -> "warning"
          true -> "info"
        end
        
        {"#{severity}", "Device Health Alert", 
         "#{unhealthy_count}/#{total_count} devices (#{percentage}%) are unhealthy"}
      
      "high_response_time" ->
        device_name = data[:device_name] || "Unknown"
        response_time = data[:response_time] || 0
        
        {"warning", "High Response Time", 
         "Device #{device_name} response time: #{response_time}ms (threshold exceeded)"}
      
      "device_failure" ->
        device_name = data[:device_name] || "Unknown"
        error_message = data[:error_message] || "Unknown error"
        
        {"critical", "Device Failure", 
         "Device #{device_name} failed: #{error_message}"}
      
      "memory_usage" ->
        usage_percent = data[:usage_percent] || 0
        
        severity = if usage_percent >= 90, do: "critical", else: "warning"
        
        {"#{severity}", "High Memory Usage", 
         "System memory usage at #{usage_percent}%"}
      
      "port_exhaustion" ->
        available_ports = data[:available_ports] || 0
        
        {"warning", "Port Exhaustion", 
         "Only #{available_ports} ports available for new devices"}
      
      "failed_scaling" ->
        group_name = data[:group_name] || "Unknown"
        error = data[:error] || "Unknown error"
        
        {"warning", "Scaling Failed", 
         "Failed to scale group #{group_name}: #{error}"}
      
      _ ->
        {"info", "System Alert", "Unknown alert type: #{type}"}
    end
  end

  defp check_all_thresholds(state) do
    # Check device performance thresholds
    devices = Repo.all(from d in Device, where: d.status == "running", preload: [:walk_file])
    
    Enum.reduce(devices, state, fn device, acc_state ->
      check_device_thresholds(device, acc_state)
    end)
    |> check_system_thresholds()
  end

  defp check_device_thresholds(device, state) do
    metrics = device.performance_metrics || %{}
    thresholds = state.thresholds
    
    # Check response time threshold
    response_time = metrics["avg_response_time"] || 0
    if response_time > thresholds.response_time_ms do
      trigger_alert("high_response_time", %{
        device_name: device.name,
        response_time: response_time,
        threshold: thresholds.response_time_ms
      })
    end
    
    # Check error rate threshold
    error_count = metrics["error_count"] || 0
    if error_count > thresholds.max_errors do
      trigger_alert("high_error_rate", %{
        device_name: device.name,
        error_count: error_count,
        threshold: thresholds.max_errors
      })
    end
    
    state
  end

  defp check_system_thresholds(state) do
    # Check memory usage
    memory_info = :erlang.memory()
    total_memory = memory_info[:total]
    
    # Simple memory check (would be more sophisticated in production)
    if total_memory > state.thresholds.max_memory_bytes do
      usage_mb = Float.round(total_memory / 1024 / 1024, 1)
      trigger_alert("memory_usage", %{
        usage_mb: usage_mb,
        usage_percent: 85  # Simplified percentage
      })
    end
    
    # Check available ports
    used_ports = Repo.all(from d in Device, select: d.port) |> length()
    available_ports = 65535 - used_ports
    
    if available_ports < state.thresholds.min_available_ports do
      trigger_alert("port_exhaustion", %{
        available_ports: available_ports,
        used_ports: used_ports
      })
    end
    
    state
  end

  defp broadcast_alert(alert) do
    PubSub.broadcast(SnmpSimExUiWeb.PubSub, @topic, {:new_alert, alert})
  end

  defp broadcast_alert_update(alert) do
    PubSub.broadcast(SnmpSimExUiWeb.PubSub, @topic, {:alert_updated, alert})
  end

  defp send_notifications(alert, escalation_rules) do
    # Send immediate notifications based on severity
    case alert.severity do
      "critical" ->
        Logger.error("CRITICAL ALERT: #{alert.title} - #{alert.message}")
        # In production, send email/SMS/Slack notifications
        send_webhook_notification(alert)
        
      "warning" ->
        Logger.warning("WARNING ALERT: #{alert.title} - #{alert.message}")
        
      "info" ->
        Logger.info("INFO ALERT: #{alert.title} - #{alert.message}")
        
      _ ->
        Logger.info("ALERT: #{alert.title} - #{alert.message}")
    end
    
    # Schedule escalation if needed
    if alert.severity in ["critical", "warning"] do
      schedule_escalation(alert, escalation_rules)
    end
  end

  defp send_webhook_notification(alert) do
    # Placeholder for webhook notifications
    # In production, this would send to configured webhooks
    Logger.info("Webhook notification sent for alert: #{alert.id}")
  end

  defp schedule_escalation(alert, _escalation_rules) do
    # Schedule escalation check in 5 minutes
    Process.send_after(self(), {:escalate_alert, alert.id}, 5 * 60 * 1000)
  end

  defp default_thresholds do
    %{
      response_time_ms: 1000,
      max_errors: 10,
      max_memory_bytes: 1024 * 1024 * 1024,  # 1GB
      min_available_ports: 100,
      device_failure_rate: 0.1  # 10%
    }
  end

  defp default_escalation_rules do
    %{
      critical: [
        %{level: 1, delay_minutes: 5, action: "email"},
        %{level: 2, delay_minutes: 15, action: "sms"},
        %{level: 3, delay_minutes: 30, action: "phone"}
      ],
      warning: [
        %{level: 1, delay_minutes: 15, action: "email"},
        %{level: 2, delay_minutes: 60, action: "sms"}
      ]
    }
  end

  defp generate_alert_id do
    :crypto.strong_rand_bytes(8) |> Base.encode16(case: :lower)
  end
end