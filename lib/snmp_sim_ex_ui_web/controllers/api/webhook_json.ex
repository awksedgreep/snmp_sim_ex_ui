defmodule SnmpSimExUiWeb.Api.WebhookJSON do
  def index(%{webhooks: webhooks}) do
    %{
      data: Enum.map(webhooks, &webhook_data/1),
      count: length(webhooks)
    }
  end

  def show(%{webhook: webhook}) do
    %{data: webhook_data(webhook)}
  end

  def test_result(%{result: result}) do
    %{
      data: %{
        success: match?({:ok, _}, result),
        result: case result do
          {:ok, response} -> response
          {:error, reason} -> %{error: inspect(reason)}
        end
      }
    }
  end

  def events(%{events: events}) do
    %{
      data: %{
        available_events: events,
        event_descriptions: event_descriptions()
      }
    }
  end

  defp webhook_data(webhook) do
    %{
      id: webhook.id,
      name: webhook.name,
      url: webhook.url,
      events: webhook.events,
      headers: webhook.headers,
      auth_config: sanitize_auth_config(webhook.auth_config),
      retry_config: webhook.retry_config,
      status: webhook.status,
      created_at: webhook.created_at,
      last_triggered: webhook.last_triggered,
      success_count: webhook.success_count,
      failure_count: webhook.failure_count,
      reliability_score: calculate_reliability(webhook)
    }
  end

  defp sanitize_auth_config(nil), do: nil
  defp sanitize_auth_config(%{"type" => type} = config) do
    %{
      "type" => type,
      "configured" => true
    }
  end
  defp sanitize_auth_config(_), do: nil

  defp calculate_reliability(webhook) do
    total = webhook.success_count + webhook.failure_count
    if total > 0 do
      (webhook.success_count / total * 100) |> Float.round(2)
    else
      100.0
    end
  end

  defp event_descriptions do
    %{
      "alert_created" => "Triggered when a new alert is created",
      "alert_updated" => "Triggered when an alert is updated",
      "alert_resolved" => "Triggered when an alert is resolved",
      "device_status_changed" => "Triggered when a device status changes",
      "device_created" => "Triggered when a new device is created",
      "device_deleted" => "Triggered when a device is deleted",
      "job_executed" => "Triggered when a scheduled job is executed",
      "job_failed" => "Triggered when a scheduled job fails",
      "system_health_check" => "Triggered during system health checks",
      "webhook_test" => "Used for testing webhook delivery"
    }
  end
end