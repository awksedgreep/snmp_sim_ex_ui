defmodule SnmpSimExUiWeb.Api.UserSessionController do
  use SnmpSimExUiWeb, :controller

  alias SnmpSimExUi.Accounts
  alias SnmpSimExUiWeb.UserAuth

  action_fallback SnmpSimExUiWeb.FallbackController

  def create(conn, %{"user" => user_params}) do
    %{"email" => email, "password" => password} = user_params

    if user = Accounts.get_user_by_email_and_password(email, password) do
      token = Accounts.generate_user_session_token(user)
      
      conn
      |> put_status(:created)
      |> render(:session_created, %{user: user, token: token})
    else
      conn
      |> put_status(:unauthorized)
      |> render(:error, %{message: "Invalid email or password"})
    end
  end

  def delete(conn, _params) do
    token = get_bearer_token(conn)
    
    if token do
      Accounts.delete_session_token(token)
    end
    
    send_resp(conn, :no_content, "")
  end

  def validate(conn, _params) do
    # If we reach here, the token is valid (checked by the auth plug)
    user = conn.assigns[:current_user]
    render(conn, :session_valid, %{user: user})
  end

  defp get_bearer_token(conn) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> token] -> token
      _ -> nil
    end
  end
end