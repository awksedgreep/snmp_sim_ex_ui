defmodule SnmpSimExUi.Repo.Migrations.CreateDevices do
  use Ecto.Migration

  def change do
    create table(:devices, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :name, :string, null: false
      add :device_type, :string, null: false
      add :walk_file_id, references(:walk_files, type: :binary_id, on_delete: :nilify_all)
      add :port, :integer, null: false
      add :ip_address, :string, default: "127.0.0.1"
      add :community_string, :string, default: "public"
      add :device_id, :string
      add :mac_address, :string
      add :status, :string, default: "stopped"
      add :config, :map, default: %{}
      add :tags, {:array, :string}, default: []
      add :group_name, :string
      add :last_started_at, :utc_datetime
      add :last_stopped_at, :utc_datetime
      add :error_message, :text
      add :performance_metrics, :map, default: %{}

      timestamps(type: :utc_datetime)
    end

    create unique_index(:devices, [:port])
    create unique_index(:devices, [:name])
    create index(:devices, [:device_type])
    create index(:devices, [:status])
    create index(:devices, [:group_name])
    create index(:devices, [:walk_file_id])
    create index(:devices, [:tags])
  end
end
