defmodule SnmpSimExUiWeb.Api.WebhookController do
  use SnmpSimExUiWeb, :controller
  
  alias SnmpSimExUi.WebhookManager
  
  action_fallback SnmpSimExUiWeb.FallbackController

  def index(conn, _params) do
    webhooks = WebhookManager.list_webhooks()
    render(conn, :index, webhooks: webhooks)
  end

  def create(conn, %{"webhook" => webhook_params}) do
    case WebhookManager.register_webhook(webhook_params) do
      {:ok, webhook} ->
        conn
        |> put_status(:created)
        |> render(:show, webhook: webhook)
      
      {:error, reason} ->
        {:error, reason}
    end
  end

  def show(conn, %{"id" => webhook_id}) do
    webhooks = WebhookManager.list_webhooks()
    case Enum.find(webhooks, &(&1.id == webhook_id)) do
      nil ->
        {:error, :not_found}
      
      webhook ->
        render(conn, :show, webhook: webhook)
    end
  end

  def delete(conn, %{"id" => webhook_id}) do
    case WebhookManager.unregister_webhook(webhook_id) do
      {:ok, _webhook} ->
        send_resp(conn, :no_content, "")
      
      {:error, reason} ->
        {:error, reason}
    end
  end

  def test(conn, %{"id" => webhook_id}) do
    case WebhookManager.test_webhook(webhook_id) do
      {:ok, result} ->
        render(conn, :test_result, result: result)
      
      {:error, reason} ->
        {:error, reason}
    end
  end

  def available_events(conn, _params) do
    events = WebhookManager.available_events()
    render(conn, :events, events: events)
  end
end