defmodule SnmpSimExUi.WebhookManager do
  @moduledoc """
  Manages webhook notifications for various system events.
  Supports configurable triggers and delivery retries.
  """

  use GenServer
  require Logger

  alias SnmpSimExUi.{AlertManager}
  alias Phoenix.PubSub

  @http_timeout 10_000
  @max_retries 3
  @retry_delay 5_000

  defstruct [
    :id,
    :name,
    :url,
    :events,
    :headers,
    :auth_config,
    :retry_config,
    :status,
    :created_at,
    :last_triggered,
    :success_count,
    :failure_count
  ]

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def register_webhook(webhook_config) do
    GenServer.call(__MODULE__, {:register_webhook, webhook_config})
  end

  def unregister_webhook(webhook_id) do
    GenServer.call(__MODULE__, {:unregister_webhook, webhook_id})
  end

  def list_webhooks do
    GenServer.call(__MODULE__, :list_webhooks)
  end

  def trigger_webhook(event_type, event_data) do
    GenServer.cast(__MODULE__, {:trigger_webhook, event_type, event_data})
  end

  def test_webhook(webhook_id) do
    GenServer.call(__MODULE__, {:test_webhook, webhook_id})
  end

  ## GenServer Callbacks

  def init(_opts) do
    # Subscribe to system events
    AlertManager.subscribe()
    PubSub.subscribe(SnmpSimExUiWeb.PubSub, "device_updates")
    
    state = %{
      webhooks: %{},
      event_queue: :queue.new(),
      delivery_workers: %{}
    }
    
    {:ok, state}
  end

  def handle_call({:register_webhook, config}, _from, state) do
    webhook = create_webhook(config)
    new_state = %{state | webhooks: Map.put(state.webhooks, webhook.id, webhook)}
    
    Logger.info("Registered webhook: #{webhook.name} (#{webhook.id})")
    {:reply, {:ok, webhook}, new_state}
  end

  def handle_call({:unregister_webhook, webhook_id}, _from, state) do
    case Map.get(state.webhooks, webhook_id) do
      nil ->
        {:reply, {:error, "Webhook not found"}, state}
      
      webhook ->
        new_state = %{state | webhooks: Map.delete(state.webhooks, webhook_id)}
        Logger.info("Unregistered webhook: #{webhook.name} (#{webhook_id})")
        {:reply, {:ok, webhook}, new_state}
    end
  end

  def handle_call(:list_webhooks, _from, state) do
    webhooks = Map.values(state.webhooks)
    {:reply, webhooks, state}
  end

  def handle_call({:test_webhook, webhook_id}, _from, state) do
    case Map.get(state.webhooks, webhook_id) do
      nil ->
        {:reply, {:error, "Webhook not found"}, state}
      
      webhook ->
        test_payload = %{
          event_type: "webhook_test",
          data: %{
            message: "This is a test webhook notification",
            timestamp: DateTime.utc_now(),
            webhook_id: webhook.id,
            webhook_name: webhook.name
          }
        }
        
        result = deliver_webhook(webhook, test_payload)
        {:reply, result, state}
    end
  end

  def handle_cast({:trigger_webhook, event_type, event_data}, state) do
    # Find webhooks that are subscribed to this event type
    matching_webhooks = state.webhooks
                        |> Map.values()
                        |> Enum.filter(&(event_type in &1.events))
    
    # Queue delivery for each matching webhook
    Enum.each(matching_webhooks, fn webhook ->
      payload = %{
        event_type: event_type,
        data: event_data,
        timestamp: DateTime.utc_now()
      }
      
      spawn(fn -> 
        result = deliver_webhook(webhook, payload)
        GenServer.cast(__MODULE__, {:delivery_result, webhook.id, result})
      end)
    end)
    
    {:noreply, state}
  end

  def handle_cast({:delivery_result, webhook_id, result}, state) do
    case Map.get(state.webhooks, webhook_id) do
      nil ->
        {:noreply, state}
      
      webhook ->
        updated_webhook = case result do
          {:ok, _response} ->
            %{webhook |
              last_triggered: DateTime.utc_now(),
              success_count: webhook.success_count + 1,
              status: "active"
            }
          
          {:error, _reason} ->
            %{webhook |
              last_triggered: DateTime.utc_now(),
              failure_count: webhook.failure_count + 1,
              status: if(webhook.failure_count + 1 >= 10, do: "failing", else: "active")
            }
        end
        
        new_state = %{state | webhooks: Map.put(state.webhooks, webhook_id, updated_webhook)}
        {:noreply, new_state}
    end
  end

  # Handle alert events
  def handle_info({:new_alert, alert}, state) do
    trigger_webhook("alert_created", format_alert_data(alert))
    {:noreply, state}
  end

  def handle_info({:alert_updated, alert}, state) do
    trigger_webhook("alert_updated", format_alert_data(alert))
    {:noreply, state}
  end

  # Handle device events
  def handle_info({:device_status_update, device_id, new_status}, state) do
    trigger_webhook("device_status_changed", %{
      device_id: device_id,
      new_status: new_status,
      timestamp: DateTime.utc_now()
    })
    {:noreply, state}
  end

  ## Private Functions

  defp create_webhook(config) do
    %__MODULE__{
      id: generate_webhook_id(),
      name: config["name"] || config[:name],
      url: config["url"] || config[:url],
      events: config["events"] || config[:events] || [],
      headers: config["headers"] || config[:headers] || %{},
      auth_config: config["auth_config"] || config[:auth_config],
      retry_config: config["retry_config"] || config[:retry_config] || default_retry_config(),
      status: "active",
      created_at: DateTime.utc_now(),
      last_triggered: nil,
      success_count: 0,
      failure_count: 0
    }
  end

  defp deliver_webhook(webhook, payload) do
    headers = prepare_headers(webhook)
    body = Jason.encode!(payload)
    
    Logger.info("Delivering webhook: #{webhook.name} -> #{webhook.url}")
    
    case HTTPoison.post(webhook.url, body, headers, [timeout: @http_timeout]) do
      {:ok, %HTTPoison.Response{status_code: status_code}} when status_code in 200..299 ->
        Logger.info("Webhook delivery successful: #{webhook.name} (#{status_code})")
        {:ok, %{status_code: status_code}}
      
      {:ok, %HTTPoison.Response{status_code: status_code, body: response_body}} ->
        Logger.error("Webhook delivery failed: #{webhook.name} (#{status_code}) - #{response_body}")
        {:error, "HTTP #{status_code}: #{response_body}"}
      
      {:error, %HTTPoison.Error{reason: reason}} ->
        Logger.error("Webhook delivery error: #{webhook.name} - #{inspect(reason)}")
        {:error, reason}
    end
  rescue
    error ->
      Logger.error("Webhook delivery exception: #{webhook.name} - #{inspect(error)}")
      {:error, error}
  end

  defp prepare_headers(webhook) do
    base_headers = [
      {"Content-Type", "application/json"},
      {"User-Agent", "SNMPSimEx-WebUI/1.0"}
    ]
    
    custom_headers = Map.to_list(webhook.headers || %{})
    auth_headers = prepare_auth_headers(webhook.auth_config)
    
    base_headers ++ custom_headers ++ auth_headers
  end

  defp prepare_auth_headers(nil), do: []
  defp prepare_auth_headers(%{"type" => "bearer", "token" => token}) do
    [{"Authorization", "Bearer #{token}"}]
  end
  defp prepare_auth_headers(%{"type" => "basic", "username" => username, "password" => password}) do
    credentials = Base.encode64("#{username}:#{password}")
    [{"Authorization", "Basic #{credentials}"}]
  end
  defp prepare_auth_headers(%{"type" => "api_key", "header" => header, "value" => value}) do
    [{header, value}]
  end
  defp prepare_auth_headers(_), do: []

  defp format_alert_data(alert) do
    %{
      id: alert.id,
      type: alert.type,
      severity: alert.severity,
      title: alert.title,
      message: alert.message,
      status: alert.status,
      created_at: alert.created_at,
      data: alert.data
    }
  end

  defp default_retry_config do
    %{
      max_retries: @max_retries,
      retry_delay: @retry_delay,
      backoff_factor: 2
    }
  end

  defp generate_webhook_id do
    :crypto.strong_rand_bytes(8) |> Base.encode16(case: :lower)
  end

  # Available webhook events
  def available_events do
    [
      "alert_created",
      "alert_updated",
      "alert_resolved", 
      "device_status_changed",
      "device_created",
      "device_deleted",
      "job_executed",
      "job_failed",
      "system_health_check",
      "webhook_test"
    ]
  end
end