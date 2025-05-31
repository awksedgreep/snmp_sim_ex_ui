defmodule SnmpSimExUi.Scheduler.Job do
  @moduledoc """
  Defines the structure for scheduled jobs
  """

  defstruct [
    :id,
    :name,
    :type,
    :schedule,
    :target,
    :config,
    :status,
    :created_at,
    :last_run,
    :next_run,
    :run_count,
    :error_count
  ]

  @type t :: %__MODULE__{
    id: String.t(),
    name: String.t(),
    type: String.t(),
    schedule: String.t(),
    target: String.t(),
    config: map(),
    status: String.t(),
    created_at: DateTime.t(),
    last_run: DateTime.t() | nil,
    next_run: DateTime.t() | nil,
    run_count: integer(),
    error_count: integer()
  }

  @job_types [
    "start_devices",
    "stop_devices", 
    "restart_devices",
    "scale_group",
    "health_check",
    "cleanup"
  ]

  @job_statuses [
    "active",
    "paused", 
    "cancelled",
    "failed"
  ]

  def job_types, do: @job_types
  def job_statuses, do: @job_statuses

  def type_description(type) do
    case type do
      "start_devices" -> "Start devices matching the target criteria"
      "stop_devices" -> "Stop devices matching the target criteria"
      "restart_devices" -> "Restart devices matching the target criteria"
      "scale_group" -> "Scale device group to target count"
      "health_check" -> "Check health of target devices"
      "cleanup" -> "Clean up failed devices and resources"
      _ -> "Unknown job type"
    end
  end

  def target_examples do
    [
      %{value: "all", description: "All devices"},
      %{value: "group:cable_modems", description: "Devices in 'cable_modems' group"},
      %{value: "type:cable_modem", description: "All cable modem devices"},
      %{value: "status:failed", description: "All failed devices"},
      %{value: "device_001", description: "Specific device by name"}
    ]
  end

  def schedule_examples do
    [
      %{value: "0 * * * *", description: "Every hour"},
      %{value: "0 8 * * *", description: "Daily at 8:00 AM"},
      %{value: "0 8 * * 1", description: "Every Monday at 8:00 AM"},
      %{value: "*/5 * * * *", description: "Every 5 minutes"},
      %{value: "0 0 1 * *", description: "First day of every month"},
      %{value: "0 22 * * 0", description: "Every Sunday at 10:00 PM"}
    ]
  end
end