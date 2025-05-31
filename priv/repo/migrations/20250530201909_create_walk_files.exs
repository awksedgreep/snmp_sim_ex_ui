defmodule SnmpSimExUi.Repo.Migrations.CreateWalkFiles do
  use Ecto.Migration

  def change do
    create table(:walk_files, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :name, :string, null: false
      add :filename, :string, null: false
      add :content, :text, null: false
      add :content_type, :string, default: "walk"
      add :file_size, :integer
      add :tags, {:array, :string}, default: []
      add :device_type, :string
      add :vendor, :string
      add :version, :string
      add :description, :text
      add :oid_count, :integer
      add :parsed_data, :map
      add :upload_status, :string, default: "pending"
      add :validation_errors, {:array, :string}, default: []

      timestamps(type: :utc_datetime)
    end

    create unique_index(:walk_files, [:filename])
    create index(:walk_files, [:device_type])
    create index(:walk_files, [:vendor])
    create index(:walk_files, [:upload_status])
    create index(:walk_files, [:tags])
  end
end
