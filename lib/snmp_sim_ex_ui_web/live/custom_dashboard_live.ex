defmodule SnmpSimExUiWeb.CustomDashboardLive do
  use SnmpSimExUiWeb, :live_view

  alias SnmpSimExUi.DashboardManager

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      # Subscribe to dashboard updates
      Phoenix.PubSub.subscribe(SnmpSimExUiWeb.PubSub, "dashboard_updates")
      
      # Schedule periodic widget data refresh
      :timer.send_interval(30_000, :refresh_widgets)
    end

    socket = 
      socket
      |> assign(:dashboards, [])
      |> assign(:current_dashboard, nil)
      |> assign(:edit_mode, false)
      |> assign(:available_widgets, [])
      |> assign(:widget_data, %{})
      |> assign(:show_widget_picker, false)
      |> assign(:loading, true)

    # Load initial data
    {:ok, fetch_dashboards(socket)}
  end

  @impl true
  def handle_params(%{"dashboard_id" => dashboard_id}, _uri, socket) do
    socket = load_dashboard(socket, dashboard_id)
    {:noreply, socket}
  end

  def handle_params(_params, _uri, socket) do
    # Load default dashboard if no specific one requested
    case socket.assigns.dashboards do
      [first_dashboard | _] ->
        socket = load_dashboard(socket, first_dashboard.id)
        {:noreply, socket}
      
      [] ->
        {:noreply, assign(socket, :loading, false)}
    end
  end

  @impl true
  def handle_event("select_dashboard", %{"dashboard_id" => dashboard_id}, socket) do
    socket = load_dashboard(socket, dashboard_id)
    {:noreply, push_patch(socket, to: "/custom-dashboard/#{dashboard_id}")}
  end

  def handle_event("toggle_edit_mode", _params, socket) do
    new_edit_mode = !socket.assigns.edit_mode
    
    socket = socket
             |> assign(:edit_mode, new_edit_mode)
             |> assign(:show_widget_picker, false)
    
    {:noreply, socket}
  end

  def handle_event("show_widget_picker", _params, socket) do
    available_widgets = DashboardManager.get_available_widgets()
    
    socket = socket
             |> assign(:available_widgets, available_widgets)
             |> assign(:show_widget_picker, true)
    
    {:noreply, socket}
  end

  def handle_event("hide_widget_picker", _params, socket) do
    {:noreply, assign(socket, :show_widget_picker, false)}
  end

  def handle_event("add_widget", %{"widget_type" => widget_type}, socket) do
    case socket.assigns.current_dashboard do
      nil ->
        {:noreply, put_flash(socket, :error, "No dashboard selected")}
      
      dashboard ->
        widget_config = %{
          type: widget_type,
          title: get_widget_title(widget_type),
          position: find_next_position(dashboard.widgets),
          config: %{}
        }
        
        case DashboardManager.add_widget(dashboard.id, widget_config) do
          {:ok, _widget} ->
            socket = socket
                     |> assign(:show_widget_picker, false)
                     |> load_dashboard(dashboard.id)
                     |> put_flash(:info, "Widget added successfully")
            
            {:noreply, socket}
          
          {:error, reason} ->
            {:noreply, put_flash(socket, :error, "Failed to add widget: #{reason}")}
        end
    end
  end

  def handle_event("remove_widget", %{"widget_id" => widget_id}, socket) do
    case socket.assigns.current_dashboard do
      nil ->
        {:noreply, put_flash(socket, :error, "No dashboard selected")}
      
      dashboard ->
        case DashboardManager.remove_widget(dashboard.id, widget_id) do
          {:ok, _} ->
            socket = socket
                     |> load_dashboard(dashboard.id)
                     |> put_flash(:info, "Widget removed successfully")
            
            {:noreply, socket}
          
          {:error, reason} ->
            {:noreply, put_flash(socket, :error, "Failed to remove widget: #{reason}")}
        end
    end
  end

  def handle_event("update_widget_position", params, socket) do
    %{
      "widget_id" => widget_id,
      "x" => x,
      "y" => y,
      "w" => w,
      "h" => h
    } = params
    
    case socket.assigns.current_dashboard do
      nil ->
        {:noreply, socket}
      
      dashboard ->
        position = %{x: x, y: y, w: w, h: h}
        
        case DashboardManager.update_widget(dashboard.id, widget_id, %{position: position}) do
          {:ok, _widget} ->
            {:noreply, load_dashboard(socket, dashboard.id)}
          
          {:error, _reason} ->
            {:noreply, socket}
        end
    end
  end

  def handle_event("create_dashboard", %{"name" => name}, socket) do
    user_id = get_current_user_id(socket)
    
    case DashboardManager.create_dashboard(name, user_id) do
      {:ok, dashboard} ->
        socket = socket
                 |> fetch_dashboards()
                 |> load_dashboard(dashboard.id)
                 |> put_flash(:info, "Dashboard created successfully")
        
        {:noreply, push_patch(socket, to: "/custom-dashboard/#{dashboard.id}")}
      
      {:error, reason} ->
        {:noreply, put_flash(socket, :error, "Failed to create dashboard: #{reason}")}
    end
  end

  def handle_event("delete_dashboard", %{"dashboard_id" => dashboard_id}, socket) do
    case DashboardManager.delete_dashboard(dashboard_id) do
      {:ok, _} ->
        socket = socket
                 |> fetch_dashboards()
                 |> assign(:current_dashboard, nil)
                 |> put_flash(:info, "Dashboard deleted successfully")
        
        {:noreply, push_patch(socket, to: "/custom-dashboard")}
      
      {:error, reason} ->
        {:noreply, put_flash(socket, :error, "Failed to delete dashboard: #{reason}")}
    end
  end

  def handle_event("refresh_dashboard", _params, socket) do
    case socket.assigns.current_dashboard do
      nil -> {:noreply, socket}
      dashboard -> {:noreply, load_dashboard(socket, dashboard.id)}
    end
  end

  @impl true
  def handle_info(:refresh_widgets, socket) do
    if socket.assigns.current_dashboard && !socket.assigns.edit_mode do
      {:noreply, refresh_widget_data(socket)}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:dashboard_updated, _dashboard}, socket) do
    case socket.assigns.current_dashboard do
      nil -> {:noreply, socket}
      dashboard -> {:noreply, load_dashboard(socket, dashboard.id)}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="custom-dashboard-container">
      <!-- Header -->
      <div class="dashboard-header mb-6">
        <div class="flex justify-between items-center">
          <div>
            <h1 class="text-3xl font-bold text-gray-900">Custom Dashboards</h1>
            <p class="text-gray-600">Create and customize your monitoring dashboards</p>
          </div>
          
          <div class="flex space-x-3">
            <%= if @current_dashboard do %>
              <button 
                phx-click="refresh_dashboard"
                class="bg-gray-600 text-white px-4 py-2 rounded hover:bg-gray-700"
              >
                Refresh
              </button>
              
              <button 
                phx-click="toggle_edit_mode"
                class={[
                  "px-4 py-2 rounded",
                  if(@edit_mode, do: "bg-green-600 text-white hover:bg-green-700", else: "bg-blue-600 text-white hover:bg-blue-700")
                ]}
              >
                <%= if @edit_mode, do: "Done Editing", else: "Edit" %>
              </button>
            <% end %>
            
            <button 
              phx-click="show_create_modal"
              class="bg-indigo-600 text-white px-4 py-2 rounded hover:bg-indigo-700"
            >
              New Dashboard
            </button>
          </div>
        </div>
      </div>

      <!-- Dashboard Selection -->
      <%= if length(@dashboards) > 0 do %>
        <div class="dashboard-tabs mb-6">
          <div class="border-b border-gray-200">
            <nav class="-mb-px flex space-x-8">
              <%= for dashboard <- @dashboards do %>
                <button
                  phx-click="select_dashboard"
                  phx-value-dashboard_id={dashboard.id}
                  class={[
                    "py-2 px-1 border-b-2 font-medium text-sm",
                    if(@current_dashboard && @current_dashboard.id == dashboard.id,
                      do: "border-indigo-500 text-indigo-600",
                      else: "border-transparent text-gray-500 hover:text-gray-700 hover:border-gray-300"
                    )
                  ]}
                >
                  <%= dashboard.name %>
                </button>
              <% end %>
            </nav>
          </div>
        </div>
      <% end %>

      <!-- Dashboard Content -->
      <%= if @loading do %>
        <div class="flex justify-center items-center h-64">
          <div class="animate-spin rounded-full h-12 w-12 border-b-2 border-indigo-600"></div>
        </div>
      <% else %>
        <%= if @current_dashboard do %>
          <div class="dashboard-content">
            <!-- Edit Mode Controls -->
            <%= if @edit_mode do %>
              <div class="edit-controls mb-4 p-4 bg-yellow-50 border border-yellow-200 rounded">
                <div class="flex justify-between items-center">
                  <span class="text-yellow-800 font-medium">Edit Mode Active</span>
                  <div class="space-x-2">
                    <button 
                      phx-click="show_widget_picker"
                      class="bg-green-600 text-white px-3 py-1 rounded text-sm hover:bg-green-700"
                    >
                      Add Widget
                    </button>
                  </div>
                </div>
              </div>
            <% end %>

            <!-- Widget Grid -->
            <div class="dashboard-grid">
              <%= render_dashboard_grid(assigns) %>
            </div>
          </div>
        <% else %>
          <div class="text-center py-12">
            <div class="text-gray-500">
              <h3 class="text-lg font-medium mb-2">No Dashboard Selected</h3>
              <p>Select a dashboard from the tabs above or create a new one.</p>
            </div>
          </div>
        <% end %>
      <% end %>

      <!-- Widget Picker Modal -->
      <%= if @show_widget_picker do %>
        <%= render_widget_picker(assigns) %>
      <% end %>
    </div>
    """
  end

  defp render_dashboard_grid(assigns) do
    ~H"""
    <div class="grid grid-cols-6 gap-4 auto-rows-min">
      <%= for widget <- @current_dashboard.widgets do %>
        <%= render_widget(widget, @widget_data, @edit_mode) %>
      <% end %>
    </div>
    """
  end

  defp render_widget(widget, widget_data, edit_mode) do
    data = Map.get(widget_data, widget.id, %{})
    
    # Calculate grid position classes
    col_span = "col-span-#{min(widget.position.w, 6)}"
    row_span = "row-span-#{widget.position.h}"
    
    assigns = %{
      widget: widget,
      data: data,
      edit_mode: edit_mode,
      col_span: col_span,
      row_span: row_span
    }

    ~H"""
    <div class={[
      "dashboard-widget bg-white border border-gray-200 rounded-lg p-4 relative",
      @col_span,
      @row_span
    ]}>
      <!-- Widget Header -->
      <div class="widget-header flex justify-between items-center mb-3">
        <h3 class="text-sm font-semibold text-gray-900"><%= @widget.title %></h3>
        
        <%= if @edit_mode do %>
          <button 
            phx-click="remove_widget"
            phx-value-widget_id={@widget.id}
            class="text-red-600 hover:text-red-800 text-xs"
          >
            ✕
          </button>
        <% end %>
      </div>

      <!-- Widget Content -->
      <div class="widget-content">
        <%= render_widget_content(@widget.type, @data) %>
      </div>
    </div>
    """
  end

  defp render_widget_content("device_count", data) do
    assigns = %{data: data}
    
    ~H"""
    <div class="grid grid-cols-3 gap-4 text-center">
      <div>
        <div class="text-2xl font-bold text-blue-600"><%= Map.get(@data, :total, 0) %></div>
        <div class="text-xs text-gray-500">Total</div>
      </div>
      <div>
        <div class="text-2xl font-bold text-green-600"><%= Map.get(@data, :active, 0) %></div>
        <div class="text-xs text-gray-500">Active</div>
      </div>
      <div>
        <div class="text-2xl font-bold text-red-600"><%= Map.get(@data, :inactive, 0) %></div>
        <div class="text-xs text-gray-500">Inactive</div>
      </div>
    </div>
    """
  end

  defp render_widget_content("system_health", data) do
    assigns = %{data: data}
    status = Map.get(data, :status, "unknown")
    
    ~H"""
    <div class="text-center">
      <div class={[
        "inline-block px-3 py-1 rounded-full text-sm font-medium",
        case status do
          "healthy" -> "bg-green-100 text-green-800"
          "warning" -> "bg-yellow-100 text-yellow-800" 
          "error" -> "bg-red-100 text-red-800"
          _ -> "bg-gray-100 text-gray-800"
        end
      ]}>
        <%= String.capitalize(status) %>
      </div>
      <div class="mt-2 text-xs text-gray-500">System Status</div>
    </div>
    """
  end

  defp render_widget_content("performance_chart", data) do
    assigns = %{data: data}
    
    ~H"""
    <div class="h-32">
      <%= if Map.has_key?(@data, :data_points) do %>
        <div class="text-xs text-gray-500 mb-2">
          <%= Map.get(@data, :metric, "Performance") %> - Last <%= Map.get(@data, :timeframe, 24) %>h
        </div>
        <!-- Simple chart visualization -->
        <div class="flex items-end space-x-1 h-24">
          <%= for point <- Enum.take(@data.data_points, 12) do %>
            <div 
              class="bg-blue-500 flex-1 rounded-t"
              style={"height: #{point.value}%"}
              title={"#{point.value}% at #{Calendar.strftime(point.timestamp, "%H:%M")}"}
            ></div>
          <% end %>
        </div>
      <% else %>
        <div class="text-center text-gray-500 text-sm">No data available</div>
      <% end %>
    </div>
    """
  end

  defp render_widget_content("recent_alerts", data) do
    assigns = %{data: data}
    alerts = Map.get(data, :alerts, [])
    
    ~H"""
    <div class="space-y-2">
      <%= if length(alerts) > 0 do %>
        <%= for alert <- alerts do %>
          <div class="flex items-center text-sm">
            <div class={[
              "w-2 h-2 rounded-full mr-2",
              case alert.severity do
                "error" -> "bg-red-500"
                "warning" -> "bg-yellow-500"
                _ -> "bg-blue-500"
              end
            ]}></div>
            <div class="flex-1 truncate"><%= alert.title %></div>
          </div>
        <% end %>
      <% else %>
        <div class="text-center text-gray-500 text-sm">No recent alerts</div>
      <% end %>
    </div>
    """
  end

  defp render_widget_content("top_devices", data) do
    assigns = %{data: data}
    devices = Map.get(data, :devices, [])
    
    ~H"""
    <div class="space-y-2">
      <%= if length(devices) > 0 do %>
        <%= for device <- Enum.take(devices, 5) do %>
          <div class="flex justify-between text-sm">
            <span class="truncate"><%= device.name %></span>
            <span class="font-medium"><%= device.value %></span>
          </div>
        <% end %>
      <% else %>
        <div class="text-center text-gray-500 text-sm">No device data</div>
      <% end %>
    </div>
    """
  end

  defp render_widget_content("usage_stats", data) do
    assigns = %{data: data}
    
    ~H"""
    <div class="grid grid-cols-2 gap-4 text-center">
      <div>
        <div class="text-lg font-bold text-indigo-600"><%= Map.get(@data, :total_requests, 0) %></div>
        <div class="text-xs text-gray-500">Total Requests</div>
      </div>
      <div>
        <div class="text-lg font-bold text-purple-600"><%= Map.get(@data, :unique_oids, 0) %></div>
        <div class="text-xs text-gray-500">Unique OIDs</div>
      </div>
    </div>
    """
  end

  defp render_widget_content(_type, _data) do
    assigns = %{}
    
    ~H"""
    <div class="text-center text-gray-500 text-sm">
      Widget content not available
    </div>
    """
  end

  defp render_widget_picker(assigns) do
    ~H"""
    <div class="fixed inset-0 bg-black bg-opacity-50 flex items-center justify-center z-50">
      <div class="bg-white rounded-lg p-6 max-w-2xl w-full mx-4 max-h-96 overflow-y-auto">
        <div class="flex justify-between items-center mb-4">
          <h3 class="text-lg font-semibold">Add Widget</h3>
          <button 
            phx-click="hide_widget_picker"
            class="text-gray-400 hover:text-gray-600"
          >
            ✕
          </button>
        </div>
        
        <div class="grid grid-cols-2 gap-4">
          <%= for widget <- @available_widgets do %>
            <div 
              class="border border-gray-200 rounded-lg p-4 hover:border-indigo-500 cursor-pointer"
              phx-click="add_widget"
              phx-value-widget_type={widget.type}
            >
              <h4 class="font-medium text-gray-900"><%= widget.name %></h4>
              <p class="text-sm text-gray-600 mt-1"><%= widget.description %></p>
              <div class="mt-2">
                <span class="inline-block bg-gray-100 text-gray-800 text-xs px-2 py-1 rounded">
                  <%= widget.category %>
                </span>
                <span class="inline-block bg-blue-100 text-blue-800 text-xs px-2 py-1 rounded ml-1">
                  <%= widget.size %>
                </span>
              </div>
            </div>
          <% end %>
        </div>
      </div>
    </div>
    """
  end

  # Helper Functions

  defp fetch_dashboards(socket) do
    user_id = get_current_user_id(socket)
    dashboards = DashboardManager.list_dashboards(user_id)
    
    socket
    |> assign(:dashboards, dashboards)
    |> assign(:loading, false)
  end

  defp load_dashboard(socket, dashboard_id) do
    case DashboardManager.get_dashboard(dashboard_id) do
      {:ok, dashboard} ->
        socket = socket
                 |> assign(:current_dashboard, dashboard)
                 |> assign(:loading, false)
        
        refresh_widget_data(socket)
      
      {:error, _reason} ->
        socket
        |> assign(:current_dashboard, nil)
        |> assign(:loading, false)
    end
  end

  defp refresh_widget_data(socket) do
    case socket.assigns.current_dashboard do
      nil ->
        socket
      
      dashboard ->
        widget_data = dashboard.widgets
                      |> Enum.reduce(%{}, fn widget, acc ->
                        data = DashboardManager.get_widget_data(widget.id, widget.type, widget.config)
                        Map.put(acc, widget.id, data)
                      end)
        
        assign(socket, :widget_data, widget_data)
    end
  end

  defp find_next_position(widgets) do
    # Simple algorithm to find next available position
    max_y = widgets
            |> Enum.map(&(&1.position.y + &1.position.h))
            |> Enum.max(fn -> 0 end)
    
    %{x: 0, y: max_y, w: 2, h: 1}
  end

  defp get_widget_title(widget_type) do
    case widget_type do
      "device_count" -> "Device Count"
      "system_health" -> "System Health"
      "performance_chart" -> "Performance Chart"
      "recent_alerts" -> "Recent Alerts"
      "top_devices" -> "Top Devices"
      "usage_stats" -> "Usage Statistics"
      _ -> "Widget"
    end
  end

  defp get_current_user_id(socket) do
    # In a real implementation, this would get the user ID from the session
    case socket.assigns[:current_user] do
      %{id: user_id} -> user_id
      _ -> "default_user"
    end
  end
end