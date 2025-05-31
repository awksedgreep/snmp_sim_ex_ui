defmodule SnmpSimExUiWeb.Api.WalkFileJSON do
  alias SnmpSimExUi.WalkFile

  @doc """
  Renders a list of walk files.
  """
  def index(%{walk_files: walk_files}) do
    %{data: for(walk_file <- walk_files, do: data(walk_file))}
  end

  @doc """
  Renders a single walk file.
  """
  def show(%{walk_file: walk_file}) do
    %{data: data(walk_file)}
  end

  @doc """
  Renders walk file validation errors.
  """
  def errors(%{changeset: changeset}) do
    %{errors: Ecto.Changeset.traverse_errors(changeset, &translate_error/1)}
  end

  @doc """
  Renders a simple error message.
  """
  def error(%{message: message}) do
    %{error: message}
  end

  @doc """
  Renders walk file statistics.
  """
  def statistics(%{statistics: stats}) do
    %{data: stats}
  end

  defp data(%WalkFile{} = walk_file) do
    %{
      id: walk_file.id,
      name: walk_file.name,
      filename: walk_file.filename,
      content_type: walk_file.content_type,
      file_size: walk_file.file_size,
      tags: walk_file.tags,
      device_type: walk_file.device_type,
      vendor: walk_file.vendor,
      version: walk_file.version,
      description: walk_file.description,
      oid_count: walk_file.oid_count,
      upload_status: walk_file.upload_status,
      validation_errors: walk_file.validation_errors,
      inserted_at: walk_file.inserted_at,
      updated_at: walk_file.updated_at
    }
  end

  defp translate_error({msg, opts}) do
    Enum.reduce(opts, msg, fn {key, value}, acc ->
      String.replace(acc, "%{#{key}}", fn _ -> to_string(value) end)
    end)
  end
end