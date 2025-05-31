defmodule SnmpSimExUiWeb.ApiAuthPlug do
  @moduledoc """
  API authentication plug following Phoenix guidelines.
  Supports Bearer token authentication using session tokens.
  """

  import Plug.Conn
  require Logger

  alias SnmpSimExUi.Accounts

  def init(opts) do
    opts
  end

  def call(conn, _opts) do
    case get_bearer_token(conn) do
      nil ->
        unauthorized_response(conn, "Missing authorization token")
      
      token ->
        case Accounts.get_user_by_session_token(token) do
          nil ->
            unauthorized_response(conn, "Invalid or expired token")
          
          user ->
            conn
            |> assign(:current_user, user)
            |> assign(:token, token)
        end
    end
  end

  defp get_bearer_token(conn) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> token] -> token
      _ -> nil
    end
  end

  defp unauthorized_response(conn, message) do
    Logger.warning("API authentication failed: #{message} for #{conn.method} #{conn.request_path}")
    
    conn
    |> put_status(:unauthorized)
    |> put_resp_content_type("application/json")
    |> send_resp(401, Jason.encode!(%{
      error: "Unauthorized",
      message: message,
      required_auth: "Bearer token required",
      example: "Authorization: Bearer your-session-token-here"
    }))
    |> halt()
  end

  # Helper function to get current user
  def current_user(conn) do
    conn.assigns[:current_user]
  end
end