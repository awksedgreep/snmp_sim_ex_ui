defmodule SnmpSimExUi.TopologyManager do
  @moduledoc """
  Manages network topology mapping and visualization for SNMP devices.
  Discovers relationships, creates network maps, and provides topology data.
  """

  use GenServer
  require Logger

  alias SnmpSimExUi.{DeviceManager, Device, Repo}

  @discovery_interval 300_000  # 5 minutes
  @topology_cache_ttl 600_000  # 10 minutes

  defstruct [
    :id,
    :name,
    :description,
    :devices,
    :connections,
    :layout,
    :metadata,
    :created_at,
    :updated_at
  ]

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def discover_topology(force \\ false) do
    GenServer.call(__MODULE__, {:discover_topology, force})
  end

  def get_topology_data(layout \\ "auto") do
    GenServer.call(__MODULE__, {:get_topology_data, layout})
  end

  def create_custom_topology(name, devices, connections, layout \\ %{}) do
    GenServer.call(__MODULE__, {:create_custom_topology, name, devices, connections, layout})
  end

  def list_topologies do
    GenServer.call(__MODULE__, :list_topologies)
  end

  def get_device_neighbors(device_id) do
    GenServer.call(__MODULE__, {:get_device_neighbors, device_id})
  end

  def analyze_network_paths(source_device, target_device) do
    GenServer.call(__MODULE__, {:analyze_paths, source_device, target_device})
  end

  ## GenServer Callbacks

  def init(_opts) do
    # Schedule periodic topology discovery
    :timer.send_interval(@discovery_interval, :discover_topology)
    
    state = %{
      discovered_topology: nil,
      custom_topologies: %{},
      device_connections: %{},
      last_discovery: nil,
      topology_cache: %{}
    }
    
    # Initial discovery
    send(self(), :discover_topology)
    
    {:ok, state}
  end

  def handle_call({:discover_topology, force}, _from, state) do
    if force || should_rediscover?(state.last_discovery) do
      topology = perform_topology_discovery()
      new_state = %{state | 
        discovered_topology: topology,
        last_discovery: DateTime.utc_now()
      }
      {:reply, {:ok, topology}, new_state}
    else
      {:reply, {:ok, state.discovered_topology}, state}
    end
  end

  def handle_call({:get_topology_data, layout}, _from, state) do
    topology_data = build_topology_visualization(state.discovered_topology, layout)
    {:reply, topology_data, state}
  end

  def handle_call({:create_custom_topology, name, devices, connections, layout}, _from, state) do
    topology_id = generate_topology_id()
    
    custom_topology = %__MODULE__{
      id: topology_id,
      name: name,
      devices: devices,
      connections: connections,
      layout: layout,
      created_at: DateTime.utc_now(),
      updated_at: DateTime.utc_now()
    }
    
    new_topologies = Map.put(state.custom_topologies, topology_id, custom_topology)
    new_state = %{state | custom_topologies: new_topologies}
    
    {:reply, {:ok, custom_topology}, new_state}
  end

  def handle_call(:list_topologies, _from, state) do
    all_topologies = [
      %{id: "discovered", name: "Auto-Discovered", type: "discovered", data: state.discovered_topology}
      | Map.values(state.custom_topologies) |> Enum.map(&%{id: &1.id, name: &1.name, type: "custom", data: &1})
    ]
    
    {:reply, all_topologies, state}
  end

  def handle_call({:get_device_neighbors, device_id}, _from, state) do
    neighbors = find_device_neighbors(device_id, state.discovered_topology)
    {:reply, neighbors, state}
  end

  def handle_call({:analyze_paths, source_device, target_device}, _from, state) do
    paths = find_network_paths(source_device, target_device, state.discovered_topology)
    {:reply, paths, state}
  end

  def handle_info(:discover_topology, state) do
    topology = perform_topology_discovery()
    new_state = %{state | 
      discovered_topology: topology,
      last_discovery: DateTime.utc_now()
    }
    {:noreply, new_state}
  end

  ## Topology Discovery Functions

  defp perform_topology_discovery do
    Logger.info("Starting network topology discovery")
    
    # Get devices from database since DeviceManager doesn't have list_devices/0
    devices = case Repo.all(Device) do
      devices when is_list(devices) -> devices
      _ -> []
    end
    
    connections = discover_device_connections(devices)
    groups = analyze_device_groups(devices, connections)
    
    topology = %{
      devices: format_devices_for_topology(devices),
      connections: connections,
      groups: groups,
      metrics: calculate_topology_metrics(devices, connections),
      discovered_at: DateTime.utc_now()
    }
    
    Logger.info("Topology discovery completed: #{length(devices)} devices, #{length(connections)} connections")
    topology
  end

  defp discover_device_connections(devices) do
    # Analyze device relationships based on:
    # 1. IP address ranges (same subnet)
    # 2. SNMP walk data patterns
    # 3. Device types and roles
    # 4. Configuration similarities
    
    connections = []
    
    # Group devices by subnet
    subnet_groups = group_devices_by_subnet(devices)
    
    # Create connections within subnets
    subnet_connections = subnet_groups
                        |> Enum.flat_map(fn {_subnet, subnet_devices} ->
                          create_subnet_connections(subnet_devices)
                        end)
    
    # Discover inter-subnet connections (likely routers/gateways)
    gateway_connections = discover_gateway_connections(devices, subnet_groups)
    
    # Discover device type relationships (switches -> devices, etc.)
    type_connections = discover_type_based_connections(devices)
    
    connections ++ subnet_connections ++ gateway_connections ++ type_connections
  end

  defp group_devices_by_subnet(devices) do
    devices
    |> Enum.group_by(fn device ->
      case parse_ip_subnet(device.ip_address) do
        {:ok, subnet} -> subnet
        _ -> "unknown"
      end
    end)
  end

  defp create_subnet_connections(devices) when length(devices) <= 1, do: []
  defp create_subnet_connections(devices) do
    # In a subnet, create star topology with first device as potential switch/hub
    [hub | endpoints] = devices
    
    Enum.map(endpoints, fn device ->
      %{
        source: hub.id,
        target: device.id,
        type: "subnet",
        strength: 0.8,
        metadata: %{
          subnet: parse_ip_subnet(device.ip_address),
          connection_type: "layer2"
        }
      }
    end)
  end

  defp discover_gateway_connections(devices, subnet_groups) do
    # Find devices that could be gateways (routers, firewalls)
    potential_gateways = devices
                        |> Enum.filter(fn device ->
                          device.device_type in ["router", "firewall", "gateway"] or
                          String.contains?(String.downcase(device.name || ""), ["router", "gateway", "fw"])
                        end)
    
    # Connect gateways to different subnets
    Enum.flat_map(potential_gateways, fn gateway ->
      subnet_groups
      |> Enum.filter(fn {subnet, _devices} -> 
        gateway_subnet = parse_ip_subnet(gateway.ip_address)
        subnet != gateway_subnet
      end)
      |> Enum.flat_map(fn {_subnet, subnet_devices} ->
        # Connect gateway to a representative device in each subnet
        case subnet_devices do
          [representative | _] ->
            [%{
              source: gateway.id,
              target: representative.id,
              type: "gateway",
              strength: 0.9,
              metadata: %{
                connection_type: "layer3",
                role: "inter_subnet"
              }
            }]
          [] -> []
        end
      end)
    end)
  end

  defp discover_type_based_connections(devices) do
    # Create hierarchical connections based on device types
    switches = Enum.filter(devices, &(&1.device_type == "switch"))
    endpoints = Enum.filter(devices, &(&1.device_type in ["cable_modem", "device", "endpoint"]))
    
    # Connect switches to endpoints
    Enum.flat_map(switches, fn switch ->
      # Each switch connects to nearby endpoints (same IP range)
      switch_subnet = parse_ip_subnet(switch.ip_address)
      
      endpoints
      |> Enum.filter(fn endpoint ->
        endpoint_subnet = parse_ip_subnet(endpoint.ip_address)
        endpoint_subnet == switch_subnet
      end)
      |> Enum.map(fn endpoint ->
        %{
          source: switch.id,
          target: endpoint.id,
          type: "access",
          strength: 0.7,
          metadata: %{
            connection_type: "access_port",
            role: "endpoint_connection"
          }
        }
      end)
    end)
  end

  defp analyze_device_groups(devices, connections) do
    # Create logical groups based on device characteristics
    type_groups = group_by_device_type(devices)
    subnet_groups = group_by_subnet(devices)
    role_groups = group_by_role(devices, connections)
    
    %{
      by_type: type_groups,
      by_subnet: subnet_groups,
      by_role: role_groups
    }
  end

  defp group_by_device_type(devices) do
    devices
    |> Enum.group_by(& &1.device_type)
    |> Enum.map(fn {type, devices} ->
      %{
        id: "type_#{type}",
        name: String.capitalize(type),
        type: "device_type",
        devices: Enum.map(devices, & &1.id),
        color: get_type_color(type)
      }
    end)
  end

  defp group_by_subnet(devices) do
    devices
    |> Enum.group_by(fn device ->
      case parse_ip_subnet(device.ip_address) do
        {:ok, subnet} -> subnet
        _ -> "unknown"
      end
    end)
    |> Enum.map(fn {subnet, devices} ->
      %{
        id: "subnet_#{String.replace(subnet, ".", "_")}",
        name: "Subnet #{subnet}",
        type: "subnet",
        devices: Enum.map(devices, & &1.id),
        color: get_subnet_color(subnet)
      }
    end)
  end

  defp group_by_role(devices, connections) do
    # Analyze connection patterns to determine device roles
    connection_counts = calculate_connection_counts(devices, connections)
    
    devices
    |> Enum.map(fn device ->
      role = determine_device_role(device, Map.get(connection_counts, device.id, 0))
      {role, device}
    end)
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Enum.map(fn {role, devices} ->
      %{
        id: "role_#{role}",
        name: String.capitalize(role),
        type: "role",
        devices: Enum.map(devices, & &1.id),
        color: get_role_color(role)
      }
    end)
  end

  ## Topology Visualization Functions

  defp build_topology_visualization(topology, layout) when is_nil(topology) do
    %{
      nodes: [],
      edges: [],
      groups: [],
      layout: layout,
      error: "No topology data available"
    }
  end

  defp build_topology_visualization(topology, layout) do
    nodes = build_nodes(topology.devices, topology.groups)
    edges = build_edges(topology.connections)
    layout_data = calculate_layout(nodes, edges, layout)
    
    %{
      nodes: nodes,
      edges: edges,
      groups: topology.groups,
      layout: layout_data,
      metrics: topology.metrics,
      generated_at: DateTime.utc_now()
    }
  end

  defp build_nodes(devices, groups) do
    Enum.map(devices, fn device ->
      group_info = find_device_groups(device.id, groups)
      
      %{
        id: device.id,
        label: device.name || "Device #{device.id}",
        type: device.device_type,
        status: device.status,
        ip_address: device.ip_address,
        port: device.port,
        groups: group_info,
        color: get_device_color(device),
        size: get_device_size(device),
        metadata: %{
          created_at: device.inserted_at,
          last_seen: device.updated_at
        }
      }
    end)
  end

  defp build_edges(connections) do
    Enum.map(connections, fn connection ->
      %{
        id: "#{connection.source}_#{connection.target}",
        source: connection.source,
        target: connection.target,
        type: connection.type,
        strength: connection.strength,
        color: get_connection_color(connection.type),
        width: get_connection_width(connection.strength),
        metadata: connection.metadata
      }
    end)
  end

  defp calculate_layout(nodes, edges, layout_type) do
    case layout_type do
      "force" -> calculate_force_layout(nodes, edges)
      "hierarchical" -> calculate_hierarchical_layout(nodes, edges)
      "circular" -> calculate_circular_layout(nodes)
      "grid" -> calculate_grid_layout(nodes)
      _ -> calculate_auto_layout(nodes, edges)
    end
  end

  defp calculate_force_layout(nodes, _edges) do
    # Simple force-directed layout calculation
    node_count = length(nodes)
    positions = for {node, index} <- Enum.with_index(nodes) do
      angle = 2 * :math.pi() * index / node_count
      radius = 200 + :rand.uniform(100)
      
      {node.id, %{
        x: 300 + radius * :math.cos(angle),
        y: 300 + radius * :math.sin(angle)
      }}
    end
    
    %{
      type: "force",
      positions: Map.new(positions),
      center: %{x: 300, y: 300},
      bounds: %{width: 600, height: 600}
    }
  end

  defp calculate_hierarchical_layout(nodes, _edges) do
    # Arrange nodes in hierarchy based on device types
    type_groups = Enum.group_by(nodes, & &1.type)
    levels = ["router", "firewall", "switch", "cable_modem", "device"]
    
    positions = type_groups
                |> Enum.with_index()
                |> Enum.flat_map(fn {{_type, nodes}, level_index} ->
                  y_pos = 100 + level_index * 120
                  
                  nodes
                  |> Enum.with_index()
                  |> Enum.map(fn {node, node_index} ->
                    x_pos = 100 + node_index * 150
                    {node.id, %{x: x_pos, y: y_pos}}
                  end)
                end)
    
    %{
      type: "hierarchical",
      positions: Map.new(positions),
      levels: length(type_groups),
      bounds: %{width: 800, height: 600}
    }
  end

  defp calculate_circular_layout(nodes) do
    node_count = length(nodes)
    radius = 250
    
    positions = for {node, index} <- Enum.with_index(nodes) do
      angle = 2 * :math.pi() * index / node_count
      
      {node.id, %{
        x: 300 + radius * :math.cos(angle),
        y: 300 + radius * :math.sin(angle)
      }}
    end
    
    %{
      type: "circular",
      positions: Map.new(positions),
      radius: radius,
      center: %{x: 300, y: 300}
    }
  end

  defp calculate_grid_layout(nodes) do
    node_count = length(nodes)
    cols = :math.ceil(:math.sqrt(node_count)) |> trunc()
    
    positions = for {node, index} <- Enum.with_index(nodes) do
      row = div(index, cols)
      col = rem(index, cols)
      
      {node.id, %{
        x: 100 + col * 150,
        y: 100 + row * 120
      }}
    end
    
    %{
      type: "grid",
      positions: Map.new(positions),
      grid: %{rows: :math.ceil(node_count / cols), cols: cols}
    }
  end

  defp calculate_auto_layout(nodes, edges) do
    # Choose best layout based on network characteristics
    node_count = length(nodes)
    edge_count = length(edges)
    density = if node_count > 1, do: edge_count / (node_count * (node_count - 1) / 2), else: 0
    
    cond do
      density > 0.5 -> calculate_circular_layout(nodes)
      node_count > 20 -> calculate_grid_layout(nodes)
      edge_count > node_count -> calculate_force_layout(nodes, edges)
      true -> calculate_hierarchical_layout(nodes, edges)
    end
  end

  ## Helper Functions

  defp format_devices_for_topology(devices) do
    Enum.map(devices, fn device ->
      %{
        id: device.id,
        name: device.name,
        device_type: device.device_type,
        ip_address: device.ip_address,
        port: device.port,
        status: device.status,
        created_at: device.inserted_at,
        updated_at: device.updated_at
      }
    end)
  end

  defp calculate_topology_metrics(devices, connections) do
    %{
      device_count: length(devices),
      connection_count: length(connections),
      density: calculate_network_density(devices, connections),
      diameter: calculate_network_diameter(devices, connections),
      clustering_coefficient: calculate_clustering_coefficient(devices, connections)
    }
  end

  defp should_rediscover?(nil), do: true
  defp should_rediscover?(last_discovery) do
    DateTime.diff(DateTime.utc_now(), last_discovery, :millisecond) > @topology_cache_ttl
  end

  defp parse_ip_subnet(ip_address) when is_binary(ip_address) do
    case String.split(ip_address, ".") do
      [a, b, c, _d] -> {:ok, "#{a}.#{b}.#{c}.0/24"}
      _ -> {:error, "invalid_ip"}
    end
  end
  defp parse_ip_subnet(_), do: {:error, "invalid_ip"}

  defp find_device_neighbors(device_id, topology) when is_nil(topology), do: []
  defp find_device_neighbors(device_id, topology) do
    topology.connections
    |> Enum.filter(fn conn ->
      conn.source == device_id || conn.target == device_id
    end)
    |> Enum.map(fn conn ->
      neighbor_id = if conn.source == device_id, do: conn.target, else: conn.source
      neighbor_device = Enum.find(topology.devices, &(&1.id == neighbor_id))
      
      %{
        device: neighbor_device,
        connection: conn,
        relationship: if(conn.source == device_id, do: "outbound", else: "inbound")
      }
    end)
  end

  defp find_network_paths(_source, _target, topology) when is_nil(topology), do: []
  defp find_network_paths(source_device, target_device, _topology) do
    # Simple path analysis - in a real implementation, this would use graph algorithms
    [
      %{
        path: [source_device, target_device],
        hops: 1,
        type: "direct",
        quality: "good"
      }
    ]
  end

  defp calculate_connection_counts(devices, connections) do
    devices
    |> Enum.map(fn device ->
      count = connections
              |> Enum.count(fn conn ->
                conn.source == device.id || conn.target == device.id
              end)
      
      {device.id, count}
    end)
    |> Map.new()
  end

  defp determine_device_role(device, connection_count) do
    cond do
      connection_count > 5 -> "hub"
      device.device_type in ["router", "firewall"] -> "gateway"
      device.device_type == "switch" -> "switch"
      connection_count == 1 -> "endpoint"
      true -> "node"
    end
  end

  defp find_device_groups(device_id, groups) do
    groups
    |> Map.values()
    |> Enum.flat_map(&Function.identity/1)
    |> Enum.filter(fn group ->
      device_id in group.devices
    end)
    |> Enum.map(& &1.id)
  end

  # Color and styling functions
  defp get_device_color(device) do
    case device.device_type do
      "router" -> "#FF6B6B"
      "switch" -> "#4ECDC4" 
      "firewall" -> "#FF8C42"
      "cable_modem" -> "#6BCF7F"
      _ -> "#95A5A6"
    end
  end

  defp get_device_size(device) do
    case device.device_type do
      "router" -> 40
      "firewall" -> 35
      "switch" -> 30
      _ -> 25
    end
  end

  defp get_connection_color(type) do
    case type do
      "gateway" -> "#E74C3C"
      "subnet" -> "#3498DB"
      "access" -> "#2ECC71"
      _ -> "#BDC3C7"
    end
  end

  defp get_connection_width(strength) do
    2 + strength * 3
  end

  defp get_type_color(type) do
    case type do
      "router" -> "#FF6B6B"
      "switch" -> "#4ECDC4"
      "firewall" -> "#FF8C42"
      "cable_modem" -> "#6BCF7F"
      _ -> "#95A5A6"
    end
  end

  defp get_subnet_color(subnet) do
    # Generate color based on subnet hash
    hash = :erlang.phash2(subnet)
    hue = rem(hash, 360)
    "hsl(#{hue}, 70%, 60%)"
  end

  defp get_role_color(role) do
    case role do
      "hub" -> "#E74C3C"
      "gateway" -> "#F39C12"
      "switch" -> "#3498DB"
      "endpoint" -> "#27AE60"
      _ -> "#95A5A6"
    end
  end

  # Network analysis functions (simplified implementations)
  defp calculate_network_density(devices, connections) do
    n = length(devices)
    m = length(connections)
    if n > 1, do: 2 * m / (n * (n - 1)), else: 0
  end

  defp calculate_network_diameter(_devices, _connections), do: 3  # Simplified
  defp calculate_clustering_coefficient(_devices, _connections), do: 0.3  # Simplified

  defp generate_topology_id do
    :crypto.strong_rand_bytes(8) |> Base.encode16(case: :lower)
  end
end