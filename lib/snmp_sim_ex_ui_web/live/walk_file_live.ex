defmodule SnmpSimExUiWeb.WalkFileLive do
  use SnmpSimExUiWeb, :live_view

  alias SnmpSimExUi.{WalkFile, Repo}
  import Ecto.Query

  def mount(_params, _session, socket) do
    {:ok, 
     socket
     |> assign(:walk_files, list_walk_files())
     |> assign(:uploaded_files, [])
     |> allow_upload(:walk_file, 
       accept: :any,
       max_entries: 5,
       max_file_size: 50_000_000)}
  end

  def handle_event("validate", _params, socket) do
    {:noreply, socket}
  end

  def handle_event("upload", _params, socket) do
    uploaded_files =
      consume_uploaded_entries(socket, :walk_file, fn %{path: path}, entry ->
        filename = entry.client_name
        
        case File.read(path) do
          {:ok, content} ->
            attrs = %{
              name: Path.basename(filename, Path.extname(filename)),
              filename: filename,
              content: content,
              file_size: byte_size(content)
            }

            case create_walk_file(attrs) do
              {:ok, walk_file} ->
                {:ok, walk_file}
              {:error, changeset} ->
                IO.inspect(changeset.errors, label: "Walk file creation error")
                {:postpone, :error}
            end
          {:error, reason} ->
            IO.inspect(reason, label: "File read error")
            {:postpone, :error}
        end
      end)

    case uploaded_files do
      [_ | _] = successful_uploads ->
        success_count = length(successful_uploads)
        {:noreply,
         socket
         |> put_flash(:info, "#{success_count} walk file(s) uploaded successfully!")
         |> assign(:walk_files, list_walk_files())
         |> assign(:uploaded_files, uploaded_files)}
      [] ->
        {:noreply,
         socket
         |> put_flash(:error, "Failed to upload walk files. Please check the file format and try again.")}
    end
  end

  def handle_event("cancel-upload", %{"ref" => ref}, socket) do
    {:noreply, cancel_upload(socket, :walk_file, ref)}
  end

  def handle_event("delete", %{"id" => id}, socket) do
    walk_file = Repo.get!(WalkFile, id)
    {:ok, _} = Repo.delete(walk_file)

    {:noreply,
     socket
     |> put_flash(:info, "Walk file deleted successfully")
     |> assign(:walk_files, list_walk_files())}
  end

  def handle_event("parse", %{"id" => id}, socket) do
    walk_file = Repo.get!(WalkFile, id)
    
    case parse_walk_file(walk_file) do
      {:ok, _updated_walk_file} ->
        {:noreply,
         socket
         |> put_flash(:info, "Walk file parsed successfully")
         |> assign(:walk_files, list_walk_files())}
      {:error, _changeset} ->
        {:noreply,
         socket
         |> put_flash(:error, "Failed to parse walk file")}
    end
  end

  defp list_walk_files do
    Repo.all(from w in WalkFile, order_by: [desc: w.inserted_at])
  end

  defp create_walk_file(attrs) do
    %WalkFile{}
    |> WalkFile.upload_changeset(attrs)
    |> Repo.insert()
  end

  defp parse_walk_file(walk_file) do
    parsed_data = SnmpSimExUi.WalkFileParser.parse(walk_file.content)
    
    # Convert tuples to maps for JSON serialization
    serializable_data = %{
      oids: Enum.map(parsed_data[:oids] || [], fn {oid, type, value} ->
        %{oid: oid, type: type, value: value}
      end),
      errors: Enum.map(parsed_data[:errors] || [], fn {line_num, message} ->
        %{line_number: line_num, message: message}
      end),
      total_lines: parsed_data[:total_lines] || 0,
      parsed_oids: parsed_data[:parsed_oids] || 0,
      error_count: parsed_data[:error_count] || 0
    }
    
    # Test JSON serialization
    case Jason.encode(serializable_data) do
      {:ok, _json} -> 
        IO.puts("✅ Data can be serialized to JSON")
      {:error, reason} -> 
        IO.puts("❌ JSON serialization failed: #{inspect(reason)}")
        IO.puts("Data: #{inspect(serializable_data)}")
    end
    
    changeset = WalkFile.changeset(walk_file, %{
      parsed_data: serializable_data,
      oid_count: length(parsed_data[:oids] || []),
      upload_status: "completed",
      device_type: detect_device_type(parsed_data),
      vendor: detect_vendor(parsed_data)
    })
    
    Repo.update(changeset)
  end

  defp detect_device_type(parsed_data) do
    oids = parsed_data[:oids] || []
    
    # Check for specific device signatures in values as well
    has_docsis_oids = Enum.any?(oids, fn {oid, _type, _value} -> String.contains?(oid, "1.3.6.1.2.1.10.127") end)
    has_cablelabs_oids = Enum.any?(oids, fn {oid, _type, _value} -> String.contains?(oid, "1.3.6.1.4.1.4491") end)
    has_cable_modem_description = Enum.any?(oids, fn {_oid, _type, value} -> 
      is_binary(value) and (String.contains?(String.downcase(value), "docsis") or 
                           String.contains?(String.downcase(value), "cable modem") or
                           String.contains?(String.downcase(value), "touchstone"))
    end)
    
    cond do
      has_docsis_oids or has_cable_modem_description ->
        "cable_modem"
      has_cablelabs_oids ->
        "cmts"
      Enum.any?(oids, fn {oid, _type, _value} -> String.contains?(oid, "1.3.6.1.2.1.2") end) ->
        "switch"
      true ->
        "custom"
    end
  end

  defp detect_vendor(parsed_data) do
    oids = parsed_data[:oids] || []
    
    # Check vendor signatures in both OIDs and values
    has_cisco_oids = Enum.any?(oids, fn {oid, _type, _value} -> String.contains?(oid, "1.3.6.1.4.1.9") end)
    has_cablelabs_oids = Enum.any?(oids, fn {oid, _type, _value} -> String.contains?(oid, "1.3.6.1.4.1.4491") end)
    has_extreme_oids = Enum.any?(oids, fn {oid, _type, _value} -> String.contains?(oid, "1.3.6.1.4.1.1916") end)
    has_arris_description = Enum.any?(oids, fn {_oid, _type, value} -> 
      is_binary(value) and String.contains?(String.downcase(value), "arris")
    end)
    
    cond do
      has_cisco_oids ->
        "Cisco"
      has_cablelabs_oids ->
        "CableLabs"
      has_extreme_oids ->
        "Extreme"
      has_arris_description ->
        "ARRIS"
      true ->
        "Unknown"
    end
  end

  def render(assigns) do
    ~H"""
    <div class="mx-auto max-w-7xl px-4 sm:px-6 lg:px-8">
      <div class="mx-auto max-w-3xl">
        <div class="bg-white dark:bg-gray-800 shadow dark:shadow-gray-800/25 sm:rounded-lg">
          <div class="px-4 py-5 sm:p-6">
            <h3 class="text-base font-semibold leading-6 text-gray-900 dark:text-white">Walk File Management</h3>
            <p class="mt-2 max-w-xl text-sm text-gray-500 dark:text-gray-400">
              Upload and manage SNMP walk files for device simulation.
            </p>
            
            <form phx-submit="upload" phx-change="validate" class="mt-5">
              <div class="space-y-6">
                <div>
                  <label class="block text-sm font-medium leading-6 text-gray-900 dark:text-white">
                    Upload Walk Files
                  </label>
                  <div class="mt-2 flex justify-center rounded-lg border border-dashed border-gray-900/25 dark:border-gray-600 px-6 py-10"
                       phx-drop-target={@uploads.walk_file.ref}>
                    <div class="text-center">
                      <svg class="mx-auto h-12 w-12 text-gray-300 dark:text-gray-400" viewBox="0 0 24 24" fill="currentColor">
                        <path fill-rule="evenodd" d="M1.5 6a2.25 2.25 0 012.25-2.25h13.5A2.25 2.25 0 0119.5 6v6a2.25 2.25 0 01-2.25 2.25H7.81l-1.94 1.94A.75.75 0 015.5 15.5v-2.25H3.75A2.25 2.25 0 011.5 12V6zM3 6.75a.75.75 0 01.75-.75h13.5a.75.75 0 01.75.75v5.25a.75.75 0 01-.75.75H6a.75.75 0 00-.53.22L4.5 13.44v-1.69a.75.75 0 00-.75-.75H3V6.75z" clip-rule="evenodd" />
                      </svg>
                      <div class="mt-4 flex text-sm leading-6 text-gray-600 dark:text-gray-400">
                        <label class="relative cursor-pointer rounded-md bg-white dark:bg-gray-800 font-semibold text-indigo-600 focus-within:outline-none focus-within:ring-2 focus-within:ring-indigo-600 focus-within:ring-offset-2 hover:text-indigo-500">
                          <span>Upload files</span>
                          <.live_file_input upload={@uploads.walk_file} class="sr-only" />
                        </label>
                        <p class="pl-1">or drag and drop</p>
                      </div>
                      <p class="text-xs leading-5 text-gray-600 dark:text-gray-400">SNMP walk files (.walk, .snmpwalk, .txt) up to 50MB</p>
                    </div>
                  </div>
                  
                  <%= for entry <- @uploads.walk_file.entries do %>
                    <div class="mt-2 rounded-md bg-gray-50 dark:bg-gray-700 px-3 py-2">
                      <div class="flex items-center justify-between">
                        <span class="text-sm text-gray-900 dark:text-white"><%= entry.client_name %></span>
                        <button type="button" phx-click="cancel-upload" phx-value-ref={entry.ref}
                                class="text-red-600 hover:text-red-800">
                          Cancel
                        </button>
                      </div>
                      <div class="mt-1">
                        <div class="h-2 bg-gray-200 dark:bg-gray-600 rounded-full">
                          <div class="h-2 bg-indigo-600 rounded-full" style={"width: #{entry.progress}%"}></div>
                        </div>
                      </div>
                    </div>
                  <% end %>
                </div>
                
                <button type="submit" 
                        class="rounded-md bg-indigo-600 px-3 py-2 text-sm font-semibold text-white shadow-sm hover:bg-indigo-500 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-indigo-600"
                        disabled={@uploads.walk_file.entries == []}>
                  Upload Files
                </button>
              </div>
            </form>
          </div>
        </div>

        <div class="mt-8 bg-white dark:bg-gray-800 shadow dark:shadow-gray-800/25 sm:rounded-lg">
          <div class="px-4 py-5 sm:p-6">
            <h3 class="text-base font-semibold leading-6 text-gray-900 dark:text-white mb-4">Walk Files</h3>
            
            <div class="overflow-hidden shadow dark:shadow-gray-800/25 ring-1 ring-black dark:ring-gray-600 ring-opacity-5 md:rounded-lg">
              <table class="min-w-full divide-y divide-gray-300">
                <thead class="bg-gray-50 dark:bg-gray-700">
                  <tr>
                    <th class="px-6 py-3 text-left text-xs font-medium text-gray-500 dark:text-gray-400 uppercase tracking-wider">Name</th>
                    <th class="px-6 py-3 text-left text-xs font-medium text-gray-500 dark:text-gray-400 uppercase tracking-wider">Device Type</th>
                    <th class="px-6 py-3 text-left text-xs font-medium text-gray-500 dark:text-gray-400 uppercase tracking-wider">Status</th>
                    <th class="px-6 py-3 text-left text-xs font-medium text-gray-500 dark:text-gray-400 uppercase tracking-wider">OIDs</th>
                    <th class="px-6 py-3 text-left text-xs font-medium text-gray-500 dark:text-gray-400 uppercase tracking-wider">Size</th>
                    <th class="relative px-6 py-3"><span class="sr-only">Actions</span></th>
                  </tr>
                </thead>
                <tbody class="bg-white dark:bg-gray-800 divide-y divide-gray-200 dark:divide-gray-600">
                  <%= for walk_file <- @walk_files do %>
                    <tr>
                      <td class="px-6 py-4 whitespace-nowrap text-sm font-medium text-gray-900 dark:text-white">
                        <%= walk_file.name %>
                      </td>
                      <td class="px-6 py-4 whitespace-nowrap text-sm text-gray-500 dark:text-gray-400">
                        <%= walk_file.device_type || "Unknown" %>
                      </td>
                      <td class="px-6 py-4 whitespace-nowrap">
                        <span class={"inline-flex rounded-full px-2 text-xs font-semibold leading-5 #{status_class(walk_file.upload_status)}"}>
                          <%= walk_file.upload_status %>
                        </span>
                      </td>
                      <td class="px-6 py-4 whitespace-nowrap text-sm text-gray-500 dark:text-gray-400">
                        <%= walk_file.oid_count || 0 %>
                      </td>
                      <td class="px-6 py-4 whitespace-nowrap text-sm text-gray-500 dark:text-gray-400">
                        <%= format_file_size(walk_file.file_size) %>
                      </td>
                      <td class="px-6 py-4 whitespace-nowrap text-right text-sm font-medium space-x-2">
                        <%= if walk_file.upload_status == "pending" do %>
                          <button phx-click="parse" phx-value-id={walk_file.id}
                                  class="text-indigo-600 hover:text-indigo-900">
                            Parse
                          </button>
                        <% end %>
                        <button phx-click="delete" phx-value-id={walk_file.id}
                                data-confirm="Are you sure?"
                                class="text-red-600 hover:text-red-900">
                          Delete
                        </button>
                      </td>
                    </tr>
                  <% end %>
                </tbody>
              </table>
            </div>
          </div>
        </div>
      </div>
    </div>
    """
  end

  defp status_class("completed"), do: "bg-green-100 dark:bg-green-900 text-green-800 dark:text-green-200"
  defp status_class("pending"), do: "bg-yellow-100 dark:bg-yellow-900 text-yellow-800 dark:text-yellow-200"
  defp status_class("processing"), do: "bg-blue-100 dark:bg-blue-900 text-blue-800 dark:text-blue-200"
  defp status_class("failed"), do: "bg-red-100 dark:bg-red-900 text-red-800 dark:text-red-200"
  defp status_class(_), do: "bg-gray-100 dark:bg-gray-700 text-gray-800 dark:text-gray-200"

  defp format_file_size(nil), do: "0 B"
  defp format_file_size(size) when size < 1024, do: "#{size} B"
  defp format_file_size(size) when size < 1024 * 1024, do: "#{Float.round(size / 1024, 1)} KB"
  defp format_file_size(size), do: "#{Float.round(size / (1024 * 1024), 1)} MB"
end