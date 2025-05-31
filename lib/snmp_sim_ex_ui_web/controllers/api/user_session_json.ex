defmodule SnmpSimExUiWeb.Api.UserSessionJSON do
  def session_created(%{user: user, token: token}) do
    %{
      data: %{
        token: token,
        user: %{
          id: user.id,
          email: user.email
        }
      },
      message: "Session created successfully"
    }
  end

  def session_valid(%{user: user}) do
    %{
      data: %{
        user: %{
          id: user.id,
          email: user.email
        },
        valid: true
      },
      message: "Session is valid"
    }
  end

  def error(%{message: message}) do
    %{
      error: message
    }
  end
end