defmodule SnmpSimExUiWeb.Api.WalkFileController do
  use SnmpSimExUiWeb, :controller

  alias SnmpSimExUi.{WalkFile, Repo}
  import Ecto.Query

  action_fallback SnmpSimExUiWeb.FallbackController

  def index(conn, params) do
    query = from(w in WalkFile, order_by: [desc: w.inserted_at])
    
    # Apply filters
    query = apply_filters(query, params)
    
    # Apply pagination
    page = String.to_integer(params["page"] || "1")
    per_page = min(String.to_integer(params["per_page"] || "50"), 100)
    
    offset = (page - 1) * per_page
    
    walk_files = query
                 |> limit(^per_page)
                 |> offset(^offset)
                 |> Repo.all()
    
    total_count = Repo.aggregate(from(w in WalkFile), :count)
    
    conn
    |> put_resp_header("x-total-count", "#{total_count}")
    |> put_resp_header("x-page", "#{page}")
    |> put_resp_header("x-per-page", "#{per_page}")
    |> render(:index, walk_files: walk_files)
  end

  def show(conn, %{"id" => id}) do
    walk_file = Repo.get!(WalkFile, id)
    render(conn, :show, walk_file: walk_file)
  end

  def create(conn, %{"walk_file" => walk_file_params}) do
    changeset = WalkFile.upload_changeset(%WalkFile{}, walk_file_params)
    
    case Repo.insert(changeset) do
      {:ok, walk_file} ->
        conn
        |> put_status(:created)
        |> render(:show, walk_file: walk_file)
      
      {:error, changeset} ->
        conn
        |> put_status(:unprocessable_entity)
        |> render(:errors, changeset: changeset)
    end
  end

  def update(conn, %{"id" => id, "walk_file" => walk_file_params}) do
    walk_file = Repo.get!(WalkFile, id)
    changeset = WalkFile.changeset(walk_file, walk_file_params)
    
    case Repo.update(changeset) do
      {:ok, walk_file} ->
        render(conn, :show, walk_file: walk_file)
      
      {:error, changeset} ->
        conn
        |> put_status(:unprocessable_entity)
        |> render(:errors, changeset: changeset)
    end
  end

  def delete(conn, %{"id" => id}) do
    walk_file = Repo.get!(WalkFile, id)
    {:ok, _walk_file} = Repo.delete(walk_file)
    
    send_resp(conn, :no_content, "")
  end

  def parse(conn, %{"id" => id}) do
    walk_file = Repo.get!(WalkFile, id)
    
    # Trigger parsing
    parsed_data = SnmpSimExUi.WalkFileParser.parse(walk_file.content)
    
    changeset = WalkFile.changeset(walk_file, %{
      parsed_data: parsed_data,
      oid_count: length(parsed_data[:oids] || []),
      upload_status: "completed"
    })
    
    case Repo.update(changeset) do
      {:ok, updated_walk_file} ->
        render(conn, :show, walk_file: updated_walk_file)
      
      {:error, changeset} ->
        conn
        |> put_status(:unprocessable_entity)
        |> render(:errors, changeset: changeset)
    end
  end

  def download(conn, %{"id" => id}) do
    walk_file = Repo.get!(WalkFile, id)
    
    conn
    |> put_resp_content_type("application/octet-stream")
    |> put_resp_header("content-disposition", "attachment; filename=\"#{walk_file.filename}\"")
    |> send_resp(200, walk_file.content)
  end

  def statistics(conn, %{"id" => id}) do
    walk_file = Repo.get!(WalkFile, id)
    
    if walk_file.parsed_data do
      stats = SnmpSimExUi.WalkFileParser.get_oid_statistics(walk_file.parsed_data)
      render(conn, :statistics, statistics: stats)
    else
      conn
      |> put_status(:unprocessable_entity)
      |> render(:error, message: "Walk file not parsed yet")
    end
  end

  defp apply_filters(query, params) do
    Enum.reduce(params, query, fn {key, value}, acc_query ->
      case key do
        "upload_status" -> from w in acc_query, where: w.upload_status == ^value
        "device_type" -> from w in acc_query, where: w.device_type == ^value
        "vendor" -> from w in acc_query, where: w.vendor == ^value
        "search" ->
          from w in acc_query,
          where: ilike(w.name, ^"%#{value}%") or 
                 ilike(w.filename, ^"%#{value}%")
        _ -> acc_query
      end
    end)
  end
end