defmodule SnmpSimExUi.WalkFile do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "walk_files" do
    field :name, :string
    field :filename, :string
    field :content, :string
    field :content_type, :string, default: "walk"
    field :file_size, :integer
    field :tags, {:array, :string}, default: []
    field :device_type, :string
    field :vendor, :string
    field :version, :string
    field :description, :string
    field :oid_count, :integer
    field :parsed_data, :map, default: %{}
    field :upload_status, :string, default: "pending"
    field :validation_errors, {:array, :string}, default: []

    has_many :devices, SnmpSimExUi.Device, foreign_key: :walk_file_id

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(walk_file, attrs) do
    walk_file
    |> cast(attrs, [
      :name, :filename, :content, :content_type, :file_size, :tags,
      :device_type, :vendor, :version, :description, :oid_count,
      :parsed_data, :upload_status, :validation_errors
    ])
    |> validate_required([:name, :filename, :content])
    |> validate_inclusion(:upload_status, ["pending", "processing", "completed", "failed"])
    |> validate_inclusion(:content_type, ["walk", "snmpwalk"])
    |> unique_constraint(:filename)
  end

  def upload_changeset(walk_file, attrs) do
    walk_file
    |> cast(attrs, [:name, :filename, :content, :file_size, :tags, :description])
    |> validate_required([:name, :filename, :content])
    |> unique_constraint(:filename)
    |> put_change(:upload_status, "pending")
  end
end