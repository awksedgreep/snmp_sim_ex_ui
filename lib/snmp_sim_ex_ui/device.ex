defmodule SnmpSimExUi.Device do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "devices" do
    field :name, :string
    field :device_type, :string
    field :port, :integer
    field :ip_address, :string, default: "127.0.0.1"
    field :community_string, :string, default: "public"
    field :device_id, :string
    field :mac_address, :string
    field :status, :string, default: "stopped"
    field :config, :map, default: %{}
    field :tags, {:array, :string}, default: []
    field :group_name, :string
    field :last_started_at, :utc_datetime
    field :last_stopped_at, :utc_datetime
    field :error_message, :string
    field :performance_metrics, :map, default: %{}

    belongs_to :walk_file, SnmpSimExUi.WalkFile, foreign_key: :walk_file_id

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(device, attrs) do
    device
    |> cast(attrs, [
      :name, :device_type, :walk_file_id, :port, :ip_address, 
      :community_string, :device_id, :mac_address, :status, :config,
      :tags, :group_name, :last_started_at, :last_stopped_at,
      :error_message, :performance_metrics
    ])
    |> validate_required([:name, :device_type, :port])
    |> validate_inclusion(:status, ["stopped", "starting", "running", "stopping", "failed"])
    |> validate_inclusion(:device_type, ["cable_modem", "cmts", "switch", "router", "custom"])
    |> validate_number(:port, greater_than: 0, less_than: 65536)
    |> unique_constraint(:port)
    |> unique_constraint(:name)
  end

  def create_changeset(device, attrs) do
    device
    |> cast(attrs, [
      :name, :device_type, :walk_file_id, :port, :ip_address,
      :community_string, :device_id, :mac_address, :config,
      :tags, :group_name
    ])
    |> validate_required([:name, :device_type, :port])
    |> validate_inclusion(:device_type, ["cable_modem", "cmts", "switch", "router", "custom"])
    |> validate_number(:port, greater_than: 0, less_than: 65536)
    |> unique_constraint(:port)
    |> unique_constraint(:name)
    |> put_change(:status, "stopped")
  end

  def status_changeset(device, attrs) do
    device
    |> cast(attrs, [:status, :last_started_at, :last_stopped_at, :error_message, :performance_metrics])
    |> validate_inclusion(:status, ["stopped", "starting", "running", "stopping", "failed"])
  end
end