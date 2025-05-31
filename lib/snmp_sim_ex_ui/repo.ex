defmodule SnmpSimExUi.Repo do
  use Ecto.Repo,
    otp_app: :snmp_sim_ex_ui,
    adapter: Ecto.Adapters.SQLite3
end
