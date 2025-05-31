defmodule SnmpSimExUiWeb.TopologyLive do
  use SnmpSimExUiWeb, :live_view

  alias SnmpSimExUi.TopologyManager

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      # Subscribe to topology updates
      Phoenix.PubSub.subscribe(SnmpSimExUiWeb.PubSub, "topology_updates")
    end

    socket = 
      socket
      |> assign(:topology_data, nil)
      |> assign(:selected_layout, "auto")
      |> assign(:topologies, [])
      |> assign(:selected_topology, "discovered")
      |> assign(:loading, true)
      |> assign(:show_groups, true)
      |> assign(:show_labels, true)
      |> assign(:selected_device, nil)

    # Load initial data
    {:ok, fetch_topology_data(socket)}
  end

  @impl true
  def handle_params(_params, _uri, socket) do
    {:noreply, socket}
  end

  @impl true
  def handle_event("refresh_topology", _params, socket) do
    TopologyManager.discover_topology(true)
    {:noreply, put_flash(socket, :info, "Topology discovery initiated") |> fetch_topology_data()}
  end

  def handle_event("change_layout", %{"layout" => layout}, socket) do
    socket = socket
             |> assign(:selected_layout, layout)
             |> assign(:loading, true)
             |> fetch_topology_with_layout(layout)
    
    {:noreply, socket}
  end

  def handle_event("select_topology", %{"topology" => topology_id}, socket) do
    socket = socket
             |> assign(:selected_topology, topology_id)
             |> assign(:loading, true)
             |> fetch_selected_topology(topology_id)
    
    {:noreply, socket}
  end

  def handle_event("toggle_groups", _params, socket) do
    {:noreply, assign(socket, :show_groups, !socket.assigns.show_groups)}
  end

  def handle_event("toggle_labels", _params, socket) do
    {:noreply, assign(socket, :show_labels, !socket.assigns.show_labels)}
  end

  def handle_event("select_device", %{"device_id" => device_id}, socket) do
    device_info = get_device_info(device_id, socket.assigns.topology_data)
    {:noreply, assign(socket, :selected_device, device_info)}
  end

  def handle_event("clear_selection", _params, socket) do
    {:noreply, assign(socket, :selected_device, nil)}
  end

  def handle_event("create_custom_topology", params, socket) do
    case create_custom_topology(params) do
      {:ok, _topology} ->
        socket = socket
                 |> put_flash(:info, "Custom topology created successfully")
                 |> fetch_topologies()
        {:noreply, socket}
      
      {:error, reason} ->
        {:noreply, put_flash(socket, :error, "Failed to create topology: #{reason}")}
    end
  end

  @impl true
  def handle_info({:topology_updated, _topology}, socket) do
    {:noreply, fetch_topology_data(socket)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="topology-container">
      <div class="topology-header">
        <h1 class="text-3xl font-bold text-gray-900">Network Topology</h1>
        <p class="text-gray-600">Visualize and analyze your SNMP device network topology</p>
      </div>

      <div class="topology-controls mb-6">
        <div class="flex flex-wrap gap-4 items-center">
          <!-- Topology Selection -->
          <div class="flex items-center space-x-2">
            <label class="text-sm font-medium text-gray-700">Topology:</label>
            <select 
              class="border border-gray-300 rounded px-3 py-1 text-sm"
              phx-change="select_topology"
              name="topology"
            >
              <%= for topology <- @topologies do %>
                <option value={topology.id} selected={topology.id == @selected_topology}>
                  <%= topology.name %>
                </option>
              <% end %>
            </select>
          </div>

          <!-- Layout Selection -->
          <div class="flex items-center space-x-2">
            <label class="text-sm font-medium text-gray-700">Layout:</label>
            <select 
              class="border border-gray-300 rounded px-3 py-1 text-sm"
              phx-change="change_layout"
              name="layout"
            >
              <option value="auto" selected={@selected_layout == "auto"}>Auto</option>
              <option value="force" selected={@selected_layout == "force"}>Force-Directed</option>
              <option value="hierarchical" selected={@selected_layout == "hierarchical"}>Hierarchical</option>
              <option value="circular" selected={@selected_layout == "circular"}>Circular</option>
              <option value="grid" selected={@selected_layout == "grid"}>Grid</option>
            </select>
          </div>

          <!-- View Options -->
          <div class="flex items-center space-x-4">
            <label class="flex items-center">
              <input 
                type="checkbox" 
                checked={@show_groups}
                phx-click="toggle_groups"
                class="mr-2"
              />
              <span class="text-sm text-gray-700">Show Groups</span>
            </label>
            
            <label class="flex items-center">
              <input 
                type="checkbox" 
                checked={@show_labels}
                phx-click="toggle_labels"
                class="mr-2"
              />
              <span class="text-sm text-gray-700">Show Labels</span>
            </label>
          </div>

          <!-- Actions -->
          <div class="flex space-x-2">
            <button 
              phx-click="refresh_topology"
              class="bg-blue-600 text-white px-4 py-2 rounded text-sm hover:bg-blue-700"
            >
              Refresh
            </button>
          </div>
        </div>
      </div>

      <div class="topology-main flex gap-6">
        <!-- Topology Visualization -->
        <div class="topology-canvas flex-1">
          <%= if @loading do %>
            <div class="flex justify-center items-center h-96">
              <div class="animate-spin rounded-full h-12 w-12 border-b-2 border-blue-600"></div>
            </div>
          <% else %>
            <%= render_topology_visualization(assigns) %>
          <% end %>
        </div>

        <!-- Side Panel -->
        <div class="topology-sidebar w-80">
          <%= render_topology_sidebar(assigns) %>
        </div>
      </div>
    </div>
    """
  end

  defp render_topology_visualization(assigns) do
    ~H"""
    <div class="topology-svg-container border border-gray-300 rounded-lg bg-white h-96 relative overflow-hidden">
      <%= if @topology_data do %>
        <svg 
          width="100%" 
          height="100%" 
          viewBox="0 0 600 400"
          class="topology-svg"
        >
          <!-- Background Grid -->
          <defs>
            <pattern id="grid" width="20" height="20" patternUnits="userSpaceOnUse">
              <path d="M 20 0 L 0 0 0 20" fill="none" stroke="#f0f0f0" stroke-width="1"/>
            </pattern>
          </defs>
          <rect width="100%" height="100%" fill="url(#grid)" />

          <!-- Groups (if enabled) -->
          <%= if @show_groups && @topology_data.groups do %>
            <%= render_topology_groups(assigns) %>
          <% end %>

          <!-- Connections/Edges -->
          <%= for edge <- @topology_data.edges do %>
            <%= render_topology_edge(edge, @topology_data.layout) %>
          <% end %>

          <!-- Devices/Nodes -->
          <%= for node <- @topology_data.nodes do %>
            <%= render_topology_node(node, @topology_data.layout, @show_labels, @selected_device) %>
          <% end %>
        </svg>

        <!-- Topology Legend -->
        <div class="absolute top-4 right-4 bg-white border border-gray-300 rounded p-3 text-xs">
          <h4 class="font-semibold mb-2">Legend</h4>
          <div class="space-y-1">
            <div class="flex items-center">
              <div class="w-4 h-4 rounded-full bg-red-500 mr-2"></div>
              <span>Router</span>
            </div>
            <div class="flex items-center">
              <div class="w-4 h-4 rounded-full bg-teal-500 mr-2"></div>
              <span>Switch</span>
            </div>
            <div class="flex items-center">
              <div class="w-4 h-4 rounded-full bg-orange-500 mr-2"></div>
              <span>Firewall</span>
            </div>
            <div class="flex items-center">
              <div class="w-4 h-4 rounded-full bg-green-500 mr-2"></div>
              <span>Cable Modem</span>
            </div>
          </div>
        </div>
      <% else %>
        <div class="flex justify-center items-center h-full text-gray-500">
          No topology data available
        </div>
      <% end %>
    </div>
    """
  end

  defp render_topology_groups(assigns) do
    ~H"""
    <!-- Group visualization would go here -->
    <!-- This would render background shapes for device groups -->
    """
  end

  defp render_topology_edge(edge, layout) do
    source_pos = get_node_position(edge.source, layout)
    target_pos = get_node_position(edge.target, layout)
    
    assigns = %{
      edge: edge,
      source_pos: source_pos,
      target_pos: target_pos
    }

    ~H"""
    <line
      x1={@source_pos.x}
      y1={@source_pos.y}
      x2={@target_pos.x}
      y2={@target_pos.y}
      stroke={@edge.color}
      stroke-width={@edge.width}
      opacity="0.6"
    />
    """
  end

  defp render_topology_node(node, layout, show_labels, selected_device) do
    position = get_node_position(node.id, layout)
    is_selected = selected_device && selected_device.id == node.id
    
    assigns = %{
      node: node,
      position: position,
      show_labels: show_labels,
      is_selected: is_selected
    }

    ~H"""
    <g class="topology-node" phx-click="select_device" phx-value-device_id={@node.id}>
      <!-- Node Circle -->
      <circle
        cx={@position.x}
        cy={@position.y}
        r={@node.size}
        fill={@node.color}
        stroke={if @is_selected, do: "#000", else: "#fff"}
        stroke-width={if @is_selected, do: "3", else: "2"}
        class="cursor-pointer hover:stroke-gray-400"
        opacity={if @node.status == "active", do: "1.0", else: "0.5"}
      />
      
      <!-- Status Indicator -->
      <%= if @node.status == "active" do %>
        <circle
          cx={@position.x + @node.size * 0.6}
          cy={@position.y - @node.size * 0.6}
          r="4"
          fill="#10B981"
          stroke="#fff"
          stroke-width="1"
        />
      <% end %>

      <!-- Node Label -->
      <%= if @show_labels do %>
        <text
          x={@position.x}
          y={@position.y + @node.size + 15}
          text-anchor="middle"
          class="text-xs fill-gray-700 pointer-events-none"
          font-family="system-ui"
        >
          <%= @node.label %>
        </text>
      <% end %>
    </g>
    """
  end

  defp render_topology_sidebar(assigns) do
    ~H"""
    <div class="space-y-6">
      <!-- Topology Info -->
      <%= if @topology_data do %>
        <div class="bg-white border border-gray-300 rounded-lg p-4">
          <h3 class="font-semibold text-gray-900 mb-3">Topology Information</h3>
          <div class="space-y-2 text-sm">
            <div class="flex justify-between">
              <span class="text-gray-600">Devices:</span>
              <span class="font-medium"><%= length(@topology_data.nodes) %></span>
            </div>
            <div class="flex justify-between">
              <span class="text-gray-600">Connections:</span>
              <span class="font-medium"><%= length(@topology_data.edges) %></span>
            </div>
            <%= if @topology_data.metrics do %>
              <div class="flex justify-between">
                <span class="text-gray-600">Density:</span>
                <span class="font-medium"><%= Float.round(@topology_data.metrics.density, 3) %></span>
              </div>
            <% end %>
            <div class="flex justify-between">
              <span class="text-gray-600">Layout:</span>
              <span class="font-medium capitalize"><%= @selected_layout %></span>
            </div>
          </div>
        </div>
      <% end %>

      <!-- Selected Device Info -->
      <%= if @selected_device do %>
        <div class="bg-white border border-gray-300 rounded-lg p-4">
          <div class="flex justify-between items-start mb-3">
            <h3 class="font-semibold text-gray-900">Device Details</h3>
            <button 
              phx-click="clear_selection"
              class="text-gray-400 hover:text-gray-600"
            >
              ✕
            </button>
          </div>
          
          <div class="space-y-2 text-sm">
            <div>
              <span class="text-gray-600">Name:</span>
              <span class="font-medium ml-2"><%= @selected_device.label %></span>
            </div>
            <div>
              <span class="text-gray-600">Type:</span>
              <span class="font-medium ml-2 capitalize"><%= @selected_device.type %></span>
            </div>
            <div>
              <span class="text-gray-600">IP Address:</span>
              <span class="font-medium ml-2"><%= @selected_device.ip_address %></span>
            </div>
            <div>
              <span class="text-gray-600">Port:</span>
              <span class="font-medium ml-2"><%= @selected_device.port %></span>
            </div>
            <div>
              <span class="text-gray-600">Status:</span>
              <span class={[
                "font-medium ml-2 capitalize",
                if(@selected_device.status == "active", do: "text-green-600", else: "text-red-600")
              ]}>
                <%= @selected_device.status %>
              </span>
            </div>
          </div>
        </div>
      <% end %>

      <!-- Device Groups -->
      <%= if @topology_data && @topology_data.groups do %>
        <div class="bg-white border border-gray-300 rounded-lg p-4">
          <h3 class="font-semibold text-gray-900 mb-3">Device Groups</h3>
          
          <%= for {group_type, groups} <- @topology_data.groups do %>
            <div class="mb-4">
              <h4 class="text-sm font-medium text-gray-700 mb-2 capitalize">
                <%= String.replace(to_string(group_type), "_", " ") %>
              </h4>
              <div class="space-y-1">
                <%= for group <- groups do %>
                  <div class="flex items-center text-xs">
                    <div 
                      class="w-3 h-3 rounded mr-2"
                      style={"background-color: #{group.color}"}
                    ></div>
                    <span><%= group.name %></span>
                    <span class="text-gray-500 ml-auto">(<%= length(group.devices) %>)</span>
                  </div>
                <% end %>
              </div>
            </div>
          <% end %>
        </div>
      <% end %>
    </div>
    """
  end

  # Helper Functions

  defp fetch_topology_data(socket) do
    case TopologyManager.get_topology_data(socket.assigns.selected_layout) do
      topology_data when not is_nil(topology_data) ->
        topologies = TopologyManager.list_topologies()
        
        socket
        |> assign(:topology_data, topology_data)
        |> assign(:topologies, topologies)
        |> assign(:loading, false)
      
      nil ->
        socket
        |> assign(:topology_data, nil)
        |> assign(:loading, false)
    end
  end

  defp fetch_topology_with_layout(socket, layout) do
    case TopologyManager.get_topology_data(layout) do
      topology_data when not is_nil(topology_data) ->
        socket
        |> assign(:topology_data, topology_data)
        |> assign(:loading, false)
      
      nil ->
        socket
        |> assign(:loading, false)
    end
  end

  defp fetch_selected_topology(socket, _topology_id) do
    # For now, just fetch the discovered topology
    # In a full implementation, this would fetch specific topology
    fetch_topology_data(socket)
  end

  defp fetch_topologies(socket) do
    topologies = TopologyManager.list_topologies()
    assign(socket, :topologies, topologies)
  end

  defp get_device_info(device_id, topology_data) when is_nil(topology_data), do: nil
  defp get_device_info(device_id, topology_data) do
    Enum.find(topology_data.nodes, &(&1.id == device_id))
  end

  defp get_node_position(node_id, layout) when is_nil(layout), do: %{x: 100, y: 100}
  defp get_node_position(node_id, layout) do
    Map.get(layout.positions, node_id, %{x: 100, y: 100})
  end

  defp create_custom_topology(_params) do
    # Implementation for creating custom topologies
    {:error, "Custom topology creation not yet implemented"}
  end
end