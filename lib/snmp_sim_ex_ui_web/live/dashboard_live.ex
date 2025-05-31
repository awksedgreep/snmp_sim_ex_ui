defmodule SnmpSimExUiWeb.DashboardLive do
  use SnmpSimExUiWeb, :live_view

  alias SnmpSimExUi.{Device, Repo, DeviceManager}
  import Ecto.Query

  def mount(_params, _session, socket) do
    if connected?(socket) do
      DeviceManager.subscribe()
      :timer.send_interval(5000, :refresh_metrics)
    end

    {:ok, 
     socket
     |> assign(:devices, list_devices_with_metrics())
     |> assign(:system_stats, calculate_system_stats())
     |> assign(:device_groups, group_devices_by_status())
     |> assign(:performance_data, get_performance_data())
     |> assign(:selected_device, nil)}
  end

  def handle_event("select_device", %{"id" => device_id}, socket) do
    device = Repo.get!(Device, device_id) |> Repo.preload([:walk_file])
    
    {:noreply, assign(socket, :selected_device, device)}
  end

  def handle_event("close_detail", _params, socket) do
    {:noreply, assign(socket, :selected_device, nil)}
  end

  def handle_event("start_device", %{"id" => id}, socket) do
    device = Repo.get!(Device, id)
    
    case DeviceManager.start_device(device) do
      {:ok, _updated_device} ->
        {:noreply,
         socket
         |> put_flash(:info, "Device starting...")
         |> refresh_all_data()}
      {:error, reason} ->
        {:noreply,
         socket
         |> put_flash(:error, "Failed to start device: #{reason}")}
    end
  end

  def handle_event("stop_device", %{"id" => id}, socket) do
    device = Repo.get!(Device, id)
    
    case DeviceManager.stop_device(device) do
      {:ok, _updated_device} ->
        {:noreply,
         socket
         |> put_flash(:info, "Device stopping...")
         |> refresh_all_data()}
      {:error, reason} ->
        {:noreply,
         socket
         |> put_flash(:error, "Failed to stop device: #{reason}")}
    end
  end

  def handle_info(:refresh_metrics, socket) do
    {:noreply, refresh_all_data(socket)}
  end

  def handle_info({:device_status_update, _device_id, _new_status}, socket) do
    {:noreply, refresh_all_data(socket)}
  end

  defp refresh_all_data(socket) do
    socket
    |> assign(:devices, list_devices_with_metrics())
    |> assign(:system_stats, calculate_system_stats())
    |> assign(:device_groups, group_devices_by_status())
    |> assign(:performance_data, get_performance_data())
  end

  defp list_devices_with_metrics do
    Repo.all(from d in Device, 
      order_by: [desc: d.last_started_at, desc: d.inserted_at], 
      preload: [:walk_file])
  end

  defp calculate_system_stats do
    devices = list_devices_with_metrics()
    
    total_devices = length(devices)
    running_devices = Enum.count(devices, &(&1.status == "running"))
    stopped_devices = Enum.count(devices, &(&1.status == "stopped"))
    failed_devices = Enum.count(devices, &(&1.status == "failed"))
    
    total_requests = devices
    |> Enum.map(fn device -> 
      get_in(device.performance_metrics, ["requests_per_second"])
      |> safe_to_number(0)
    end)
    |> Enum.filter(&is_number/1)
    |> case do
      [] -> 0
      numbers -> Enum.sum(numbers)
    end
    
    avg_response_time = devices
    |> Enum.filter(&(&1.status == "running"))
    |> Enum.map(fn device ->
      get_in(device.performance_metrics, ["avg_response_time"])
      |> safe_to_number(0)
    end)
    |> Enum.filter(&is_number/1)
    |> case do
      [] -> 0
      times -> Enum.sum(times) / length(times)
    end
    
    %{
      total_devices: total_devices,
      running_devices: running_devices,
      stopped_devices: stopped_devices,
      failed_devices: failed_devices,
      total_requests_per_second: safe_round(total_requests, 2),
      avg_response_time: safe_round(avg_response_time, 2),
      uptime_percentage: if(total_devices > 0, do: safe_round(running_devices / total_devices * 100, 1), else: 0)
    }
  end

  defp group_devices_by_status do
    devices = list_devices_with_metrics()
    
    Enum.group_by(devices, & &1.status)
  end

  # Helper function to safely convert values to numbers
  defp safe_to_number(nil, default), do: default
  defp safe_to_number(value, _default) when is_number(value), do: value
  defp safe_to_number(value, default) when is_binary(value) do
    case Float.parse(value) do
      {num, _} -> num
      :error -> default
    end
  end
  defp safe_to_number(_, default), do: default

  # Helper function to safely round numbers
  defp safe_round(value, precision) when is_number(value) and value != :infinity and value != :negative_infinity and not is_nil(value) do
    try do
      Float.round(value, precision)
    rescue
      _ -> 0
    end
  end
  defp safe_round(_, _), do: 0

  defp get_performance_data do
    # Generate mock time series data for charts
    # In a real implementation, this would come from a time series database
    current_time = DateTime.utc_now()
    
    time_points = Enum.map(0..11, fn i ->
      DateTime.add(current_time, -i * 300, :second) # Last hour, 5-minute intervals
    end) |> Enum.reverse()
    
    %{
      timestamps: Enum.map(time_points, &DateTime.to_time/1),
      requests_per_second: Enum.map(1..12, fn _ -> Enum.random(50..200) end),
      response_times: Enum.map(1..12, fn _ -> Enum.random(20..150) end),
      device_count: Enum.map(1..12, fn _ -> Enum.random(5..25) end)
    }
  end

  def render(assigns) do
    ~H"""
    <div class="mx-auto max-w-7xl px-4 sm:px-6 lg:px-8">
      <div class="mb-8">
        <h1 class="text-2xl font-bold leading-7 text-gray-900 dark:text-white sm:truncate sm:text-3xl sm:tracking-tight">
          Device Dashboard
        </h1>
        <p class="mt-2 text-sm text-gray-700 dark:text-gray-300">
          Real-time monitoring and management of all SNMP simulation devices.
        </p>
      </div>

      <!-- System Statistics Cards -->
      <div class="grid grid-cols-1 gap-5 sm:grid-cols-2 lg:grid-cols-4 mb-8">
        <%= render_stat_card("Total Devices", @system_stats.total_devices, "bg-blue-500") %>
        <%= render_stat_card("Running", @system_stats.running_devices, "bg-green-500") %>
        <%= render_stat_card("Stopped", @system_stats.stopped_devices, "bg-gray-500") %>
        <%= render_stat_card("Failed", @system_stats.failed_devices, "bg-red-500") %>
      </div>

      <!-- Performance Metrics -->
      <div class="grid grid-cols-1 gap-5 sm:grid-cols-3 mb-8">
        <%= render_metric_card("Requests/sec", "#{@system_stats.total_requests_per_second}", "↗️") %>
        <%= render_metric_card("Avg Response", "#{@system_stats.avg_response_time}ms", "⚡") %>
        <%= render_metric_card("Uptime", "#{@system_stats.uptime_percentage}%", "⏱️") %>
      </div>

      <!-- Performance Charts -->
      <div class="grid grid-cols-1 lg:grid-cols-2 gap-6 mb-8">
        <div class="bg-white dark:bg-gray-800 overflow-hidden shadow rounded-lg">
          <div class="p-6">
            <h3 class="text-lg font-medium text-gray-900 dark:text-white mb-4">Request Rate Trend</h3>
            <%= render_simple_chart(@performance_data.requests_per_second, "requests/sec") %>
          </div>
        </div>

        <div class="bg-white dark:bg-gray-800 overflow-hidden shadow rounded-lg">
          <div class="p-6">
            <h3 class="text-lg font-medium text-gray-900 dark:text-white mb-4">Response Time Trend</h3>
            <%= render_simple_chart(@performance_data.response_times, "ms") %>
          </div>
        </div>
      </div>

      <!-- Device Grid -->
      <div class="bg-white dark:bg-gray-800 shadow rounded-lg">
        <div class="px-6 py-4 border-b border-gray-200 dark:border-gray-600">
          <h3 class="text-lg font-medium text-gray-900 dark:text-white">Device Status Grid</h3>
        </div>
        
        <div class="p-6">
          <div class="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4 gap-4">
            <%= for device <- @devices do %>
              <div class={"relative rounded-lg border p-4 cursor-pointer transition-colors #{device_card_class(device.status)} hover:shadow-md"}
                   phx-click="select_device" phx-value-id={device.id}>
                
                <!-- Status Indicator -->
                <div class="absolute top-2 right-2">
                  <div class={"h-3 w-3 rounded-full #{status_indicator_class(device.status)}"}></div>
                </div>
                
                <!-- Device Info -->
                <div class="pr-6">
                  <h4 class="text-sm font-medium text-gray-900 dark:text-white truncate"><%= device.name %></h4>
                  <p class="text-xs text-gray-500 dark:text-gray-400 mt-1">
                    <%= String.replace(device.device_type, "_", " ") |> String.upcase() %>
                  </p>
                  <p class="text-xs text-gray-500 dark:text-gray-400">Port: <%= device.port %></p>
                  
                  <%= if device.status == "running" do %>
                    <div class="mt-2 space-y-1">
                      <div class="text-xs text-gray-600 dark:text-gray-300">
                        RPS: <%= get_in(device.performance_metrics, ["requests_per_second"]) || 0 %>
                      </div>
                      <div class="text-xs text-gray-600 dark:text-gray-300">
                        RT: <%= get_in(device.performance_metrics, ["avg_response_time"]) || 0 %>ms
                      </div>
                    </div>
                  <% end %>
                </div>
                
                <!-- Quick Actions -->
                <div class="mt-3 flex space-x-2" onclick="event.stopPropagation()">
                  <%= if device.status == "stopped" do %>
                    <button phx-click="start_device" phx-value-id={device.id}
                            class="inline-flex items-center rounded px-2 py-1 text-xs font-medium bg-green-100 text-green-800 hover:bg-green-200">
                      Start
                    </button>
                  <% end %>
                  <%= if device.status in ["running", "starting"] do %>
                    <button phx-click="stop_device" phx-value-id={device.id}
                            class="inline-flex items-center rounded px-2 py-1 text-xs font-medium bg-yellow-100 text-yellow-800 hover:bg-yellow-200">
                      Stop
                    </button>
                  <% end %>
                </div>
              </div>
            <% end %>
          </div>
        </div>
      </div>

      <!-- Device Detail Modal -->
      <%= if @selected_device do %>
        <div class="fixed inset-0 z-50 overflow-y-auto" aria-labelledby="modal-title" role="dialog" aria-modal="true">
          <div class="flex min-h-full items-end justify-center p-4 text-center sm:items-center sm:p-0">
            <div class="fixed inset-0 bg-gray-500 bg-opacity-75 transition-opacity" phx-click="close_detail"></div>
            
            <div class="relative transform overflow-hidden rounded-lg bg-white dark:bg-gray-800 px-4 pb-4 pt-5 text-left shadow-xl transition-all sm:my-8 sm:w-full sm:max-w-2xl sm:p-6">
              <%= render_device_detail(@selected_device) %>
            </div>
          </div>
        </div>
      <% end %>
    </div>
    """
  end

  defp render_stat_card(title, value, color_class) do
    assigns = %{title: title, value: value, color_class: color_class}
    
    ~H"""
    <div class="bg-white dark:bg-gray-800 overflow-hidden shadow rounded-lg">
      <div class="p-5">
        <div class="flex items-center">
          <div class="flex-shrink-0">
            <div class={"h-8 w-8 rounded-md #{@color_class} flex items-center justify-center"}>
              <span class="text-white font-bold text-sm"><%= @value %></span>
            </div>
          </div>
          <div class="ml-5 w-0 flex-1">
            <dl>
              <dt class="text-sm font-medium text-gray-500 dark:text-gray-400 truncate"><%= @title %></dt>
              <dd class="text-lg font-medium text-gray-900 dark:text-white"><%= @value %></dd>
            </dl>
          </div>
        </div>
      </div>
    </div>
    """
  end

  defp render_metric_card(title, value, icon) do
    assigns = %{title: title, value: value, icon: icon}
    
    ~H"""
    <div class="bg-white dark:bg-gray-800 overflow-hidden shadow rounded-lg">
      <div class="p-5">
        <div class="flex items-center justify-between">
          <div>
            <p class="text-sm font-medium text-gray-500 dark:text-gray-400"><%= @title %></p>
            <p class="text-2xl font-semibold text-gray-900 dark:text-white"><%= @value %></p>
          </div>
          <div class="text-2xl"><%= @icon %></div>
        </div>
      </div>
    </div>
    """
  end

  defp render_simple_chart(data_points, unit) do
    max_value = Enum.max(data_points, fn -> 1 end)
    assigns = %{data_points: data_points, unit: unit, max_value: max_value}
    
    ~H"""
    <div class="flex items-end space-x-1 h-32">
      <%= for {value, index} <- Enum.with_index(@data_points) do %>
        <div class="flex-1 bg-blue-200 rounded-t relative group"
             style={"height: #{value / @max_value * 100}%"}>
          <div class="absolute -top-8 left-1/2 transform -translate-x-1/2 bg-gray-800 text-white px-2 py-1 rounded text-xs opacity-0 group-hover:opacity-100 transition-opacity">
            <%= value %> <%= @unit %>
          </div>
        </div>
      <% end %>
    </div>
    <div class="mt-2 text-xs text-gray-500 dark:text-gray-400 text-center">
      Last 12 measurements
    </div>
    """
  end

  defp render_device_detail(device) do
    assigns = %{device: device}
    
    ~H"""
    <div>
      <div class="flex items-center justify-between mb-4">
        <h3 class="text-lg font-medium text-gray-900 dark:text-white">Device Details</h3>
        <button phx-click="close_detail" class="text-gray-400 hover:text-gray-600">
          <span class="sr-only">Close</span>
          <svg class="h-6 w-6" fill="none" viewBox="0 0 24 24" stroke-width="1.5" stroke="currentColor">
            <path stroke-linecap="round" stroke-linejoin="round" d="M6 18L18 6M6 6l12 12" />
          </svg>
        </button>
      </div>
      
      <div class="space-y-4">
        <div class="grid grid-cols-2 gap-4">
          <div>
            <label class="block text-sm font-medium text-gray-700 dark:text-gray-300">Name</label>
            <p class="mt-1 text-sm text-gray-900 dark:text-white"><%= @device.name %></p>
          </div>
          <div>
            <label class="block text-sm font-medium text-gray-700 dark:text-gray-300">Status</label>
            <span class={"mt-1 inline-flex rounded-full px-2 text-xs font-semibold leading-5 #{status_class(@device.status)}"}>
              <%= @device.status %>
            </span>
          </div>
          <div>
            <label class="block text-sm font-medium text-gray-700 dark:text-gray-300">Device Type</label>
            <p class="mt-1 text-sm text-gray-900 dark:text-white"><%= String.replace(@device.device_type, "_", " ") |> String.upcase() %></p>
          </div>
          <div>
            <label class="block text-sm font-medium text-gray-700 dark:text-gray-300">Port</label>
            <p class="mt-1 text-sm text-gray-900 dark:text-white"><%= @device.port %></p>
          </div>
          <div>
            <label class="block text-sm font-medium text-gray-700 dark:text-gray-300">IP Address</label>
            <p class="mt-1 text-sm text-gray-900 dark:text-white"><%= @device.ip_address %></p>
          </div>
          <div>
            <label class="block text-sm font-medium text-gray-700 dark:text-gray-300">Community</label>
            <p class="mt-1 text-sm text-gray-900 dark:text-white"><%= @device.community_string %></p>
          </div>
        </div>
        
        <%= if @device.walk_file do %>
          <div>
            <label class="block text-sm font-medium text-gray-700 dark:text-gray-300">Walk File</label>
            <p class="mt-1 text-sm text-gray-900 dark:text-white"><%= @device.walk_file.name %></p>
          </div>
        <% end %>
        
        <%= if @device.group_name do %>
          <div>
            <label class="block text-sm font-medium text-gray-700 dark:text-gray-300">Group</label>
            <p class="mt-1 text-sm text-gray-900 dark:text-white"><%= @device.group_name %></p>
          </div>
        <% end %>
        
        <%= if @device.status == "running" and @device.performance_metrics do %>
          <div>
            <label class="block text-sm font-medium text-gray-700 dark:text-gray-300 mb-2">Performance Metrics</label>
            <div class="bg-gray-50 dark:bg-gray-700 rounded-lg p-3 space-y-2">
              <div class="flex justify-between">
                <span class="text-sm text-gray-600 dark:text-gray-300">Requests/sec:</span>
                <span class="text-sm font-medium dark:text-white"><%= get_in(@device.performance_metrics, ["requests_per_second"]) || 0 %></span>
              </div>
              <div class="flex justify-between">
                <span class="text-sm text-gray-600 dark:text-gray-300">Avg Response Time:</span>
                <span class="text-sm font-medium dark:text-white"><%= get_in(@device.performance_metrics, ["avg_response_time"]) || 0 %>ms</span>
              </div>
              <div class="flex justify-between">
                <span class="text-sm text-gray-600 dark:text-gray-300">Uptime:</span>
                <span class="text-sm font-medium dark:text-white"><%= format_uptime(get_in(@device.performance_metrics, ["uptime_seconds"]) || 0) %></span>
              </div>
              <div class="flex justify-between">
                <span class="text-sm text-gray-600 dark:text-gray-300">Error Count:</span>
                <span class="text-sm font-medium dark:text-white"><%= get_in(@device.performance_metrics, ["error_count"]) || 0 %></span>
              </div>
            </div>
          </div>
        <% end %>
        
        <%= if @device.error_message do %>
          <div>
            <label class="block text-sm font-medium text-gray-700 dark:text-gray-300">Error Message</label>
            <p class="mt-1 text-sm text-red-600"><%= @device.error_message %></p>
          </div>
        <% end %>
      </div>
    </div>
    """
  end

  defp device_card_class("running"), do: "border-green-200 dark:border-green-600 bg-green-50 dark:bg-green-900/20"
  defp device_card_class("starting"), do: "border-blue-200 dark:border-blue-600 bg-blue-50 dark:bg-blue-900/20"
  defp device_card_class("stopping"), do: "border-yellow-200 dark:border-yellow-600 bg-yellow-50 dark:bg-yellow-900/20"
  defp device_card_class("stopped"), do: "border-gray-200 dark:border-gray-600 bg-gray-50 dark:bg-gray-700"
  defp device_card_class("failed"), do: "border-red-200 dark:border-red-600 bg-red-50 dark:bg-red-900/20"
  defp device_card_class(_), do: "border-gray-200 dark:border-gray-600 bg-white dark:bg-gray-800"

  defp status_indicator_class("running"), do: "bg-green-400"
  defp status_indicator_class("starting"), do: "bg-blue-400 animate-pulse"
  defp status_indicator_class("stopping"), do: "bg-yellow-400 animate-pulse"
  defp status_indicator_class("stopped"), do: "bg-gray-400"
  defp status_indicator_class("failed"), do: "bg-red-400"
  defp status_indicator_class(_), do: "bg-gray-400"

  defp status_class("running"), do: "bg-green-100 text-green-800"
  defp status_class("starting"), do: "bg-blue-100 text-blue-800"
  defp status_class("stopping"), do: "bg-yellow-100 text-yellow-800"
  defp status_class("stopped"), do: "bg-gray-100 text-gray-800"
  defp status_class("failed"), do: "bg-red-100 text-red-800"
  defp status_class(_), do: "bg-gray-100 text-gray-800"

  defp format_uptime(seconds) when is_integer(seconds) do
    cond do
      seconds < 60 -> "#{seconds}s"
      seconds < 3600 -> "#{div(seconds, 60)}m #{rem(seconds, 60)}s"
      true -> "#{div(seconds, 3600)}h #{div(rem(seconds, 3600), 60)}m"
    end
  end
  defp format_uptime(_), do: "0s"
end