defmodule SnmpSimExUiWeb.PageControllerTest do
  use SnmpSimExUiWeb.ConnCase

  test "GET /", %{conn: conn} do
    conn = get(conn, ~p"/")
    assert html_response(conn, 200) =~ "SNMP Device Simulation Management"
  end
end
