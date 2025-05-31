defmodule SnmpSimExUiWeb.SnmpTestLive do
  use SnmpSimExUiWeb, :live_view

  alias SnmpSimExUi.{Device, Repo}
  import Ecto.Query

  def mount(_params, _session, socket) do
    {:ok, 
     socket
     |> assign(:devices, list_running_devices())
     |> assign(:test_form, to_form(%{}))
     |> assign(:test_results, [])
     |> assign(:selected_device, nil)
     |> assign(:test_type, "get")
     |> assign(:loading, false)}
  end

  def handle_event("device_selected", %{"device_id" => device_id}, socket) do
    device = Repo.get!(Device, device_id)
    
    {:noreply, 
     socket
     |> assign(:selected_device, device)
     |> assign(:test_form, to_form(%{
       "ip_address" => device.ip_address,
       "port" => device.port,
       "community" => device.community_string
     }))}
  end

  def handle_event("test_type_changed", %{"test_type" => test_type}, socket) do
    {:noreply, assign(socket, :test_type, test_type)}
  end

  def handle_event("run_test", %{"test" => test_params}, socket) do
    socket = assign(socket, :loading, true)
    
    # Simulate SNMP test execution
    result = execute_snmp_test(socket.assigns.test_type, test_params)
    
    new_results = [result | socket.assigns.test_results] |> Enum.take(10)
    
    {:noreply, 
     socket
     |> assign(:test_results, new_results)
     |> assign(:loading, false)}
  end

  def handle_event("clear_results", _params, socket) do
    {:noreply, assign(socket, :test_results, [])}
  end

  defp list_running_devices do
    Repo.all(from d in Device, where: d.status == "running", order_by: d.name)
  end

  defp execute_snmp_test(test_type, params) do
    # Simulate SNMP test execution with mock responses
    target = "#{params["ip_address"]}:#{params["port"]}"
    oid = params["oid"] || "1.3.6.1.2.1.1.1.0"
    
    # Simulate processing time
    Process.sleep(Enum.random(100..500))
    
    case test_type do
      "get" ->
        simulate_get_response(target, oid, params)
      "walk" ->
        simulate_walk_response(target, oid, params)
      "bulk" ->
        simulate_bulk_response(target, oid, params)
      _ ->
        %{
          timestamp: DateTime.utc_now(),
          test_type: test_type,
          target: target,
          oid: oid,
          status: "error",
          message: "Unknown test type",
          duration: 0
        }
    end
  end

  defp simulate_get_response(target, oid, params) do
    # Simulate successful SNMP GET response
    success = Enum.random(1..10) > 1  # 90% success rate
    duration = Enum.random(10..200)
    
    if success do
      value = case oid do
        "1.3.6.1.2.1.1.1.0" -> "SNMPSimEx Virtual Device v1.0"
        "1.3.6.1.2.1.1.3.0" -> "#{Enum.random(1000..9999)}"
        "1.3.6.1.2.1.2.1.0" -> "#{Enum.random(1..48)}"
        _ -> "Sample Value #{Enum.random(100..999)}"
      end
      
      %{
        timestamp: DateTime.utc_now(),
        test_type: "GET",
        target: target,
        oid: oid,
        status: "success",
        value: value,
        duration: duration,
        community: params["community"]
      }
    else
      %{
        timestamp: DateTime.utc_now(),
        test_type: "GET",
        target: target,
        oid: oid,
        status: "error",
        message: "No response from agent",
        duration: duration,
        community: params["community"]
      }
    end
  end

  defp simulate_walk_response(target, oid, params) do
    # Simulate SNMP WALK response
    success = Enum.random(1..10) > 2  # 80% success rate
    duration = Enum.random(100..800)
    
    if success do
      oid_count = Enum.random(5..50)
      
      %{
        timestamp: DateTime.utc_now(),
        test_type: "WALK",
        target: target,
        oid: oid,
        status: "success",
        oid_count: oid_count,
        duration: duration,
        community: params["community"]
      }
    else
      %{
        timestamp: DateTime.utc_now(),
        test_type: "WALK",
        target: target,
        oid: oid,
        status: "error",
        message: "Walk operation failed",
        duration: duration,
        community: params["community"]
      }
    end
  end

  defp simulate_bulk_response(target, oid, params) do
    # Simulate SNMP GETBULK response
    success = Enum.random(1..10) > 1  # 90% success rate
    duration = Enum.random(50..300)
    
    if success do
      bulk_size = String.to_integer(params["bulk_size"] || "10")
      
      %{
        timestamp: DateTime.utc_now(),
        test_type: "GETBULK",
        target: target,
        oid: oid,
        status: "success",
        bulk_size: bulk_size,
        returned_count: min(bulk_size, Enum.random(1..bulk_size)),
        duration: duration,
        community: params["community"]
      }
    else
      %{
        timestamp: DateTime.utc_now(),
        test_type: "GETBULK",
        target: target,
        oid: oid,
        status: "error",
        message: "Bulk operation not supported",
        duration: duration,
        community: params["community"]
      }
    end
  end

  def render(assigns) do
    ~H"""
    <div class="mx-auto max-w-7xl px-4 sm:px-6 lg:px-8">
      <div class="mb-8">
        <h1 class="text-2xl font-bold leading-7 text-gray-900 dark:text-white sm:truncate sm:text-3xl sm:tracking-tight">
          SNMP Testing Tools
        </h1>
        <p class="mt-2 text-sm text-gray-700 dark:text-gray-300">
          Test and validate SNMP responses from your simulation devices.
        </p>
      </div>

      <div class="grid grid-cols-1 lg:grid-cols-2 gap-8">
        <!-- Test Configuration -->
        <div class="bg-white dark:bg-gray-800 shadow dark:shadow-gray-800/25 rounded-lg">
          <div class="px-6 py-4 border-b border-gray-200 dark:border-gray-600">
            <h3 class="text-lg font-medium text-gray-900 dark:text-white">Test Configuration</h3>
          </div>
          
          <div class="p-6">
            <!-- Device Selection -->
            <div class="mb-6">
              <label class="block text-sm font-medium text-gray-700 dark:text-gray-300 mb-2">
                Select Running Device
              </label>
              <select phx-change="device_selected" name="device_id"
                      class="block w-full rounded-md border-gray-300 dark:border-gray-600 dark:bg-gray-700 dark:text-white shadow-sm dark:shadow-gray-800/25 focus:border-indigo-500 focus:ring-indigo-500 sm:text-sm">
                <option value="">Choose a device...</option>
                <%= for device <- @devices do %>
                  <option value={device.id} 
                          selected={@selected_device && @selected_device.id == device.id}>
                    <%= device.name %> (<%= device.ip_address %>:<%= device.port %>)
                  </option>
                <% end %>
              </select>
            </div>

            <%= if @selected_device do %>
              <.form for={@test_form} phx-submit="run_test" class="space-y-4">
                <!-- Test Type -->
                <div>
                  <label class="block text-sm font-medium text-gray-700 dark:text-gray-300 mb-2">Test Type</label>
                  <div class="space-y-2">
                    <label class="inline-flex items-center">
                      <input type="radio" name="test_type" value="get" checked={@test_type == "get"}
                             phx-change="test_type_changed" class="form-radio text-indigo-600 focus:ring-indigo-500 dark:bg-gray-700 dark:border-gray-600" />
                      <span class="ml-2 text-gray-900 dark:text-white">SNMP GET</span>
                    </label>
                    <label class="inline-flex items-center">
                      <input type="radio" name="test_type" value="walk" checked={@test_type == "walk"}
                             phx-change="test_type_changed" class="form-radio text-indigo-600 focus:ring-indigo-500 dark:bg-gray-700 dark:border-gray-600" />
                      <span class="ml-2 text-gray-900 dark:text-white">SNMP WALK</span>
                    </label>
                    <label class="inline-flex items-center">
                      <input type="radio" name="test_type" value="bulk" checked={@test_type == "bulk"}
                             phx-change="test_type_changed" class="form-radio text-indigo-600 focus:ring-indigo-500 dark:bg-gray-700 dark:border-gray-600" />
                      <span class="ml-2 text-gray-900 dark:text-white">SNMP GETBULK</span>
                    </label>
                  </div>
                </div>

                <!-- Connection Details -->
                <div class="grid grid-cols-2 gap-4">
                  <div>
                    <label class="block text-sm font-medium text-gray-700 dark:text-gray-300">IP Address</label>
                    <input type="text" name="test[ip_address]" value={@test_form.params["ip_address"] || ""}
                           class="mt-1 block w-full rounded-md border-gray-300 dark:border-gray-600 dark:bg-gray-700 dark:text-white shadow-sm dark:shadow-gray-800/25 focus:border-indigo-500 focus:ring-indigo-500 sm:text-sm" />
                  </div>
                  <div>
                    <label class="block text-sm font-medium text-gray-700 dark:text-gray-300">Port</label>
                    <input type="number" name="test[port]" value={@test_form.params["port"] || ""}
                           class="mt-1 block w-full rounded-md border-gray-300 dark:border-gray-600 dark:bg-gray-700 dark:text-white shadow-sm dark:shadow-gray-800/25 focus:border-indigo-500 focus:ring-indigo-500 sm:text-sm" />
                  </div>
                </div>

                <div>
                  <label class="block text-sm font-medium text-gray-700 dark:text-gray-300">Community String</label>
                  <input type="text" name="test[community]" value={@test_form.params["community"] || "public"}
                         class="mt-1 block w-full rounded-md border-gray-300 dark:border-gray-600 dark:bg-gray-700 dark:text-white shadow-sm dark:shadow-gray-800/25 focus:border-indigo-500 focus:ring-indigo-500 sm:text-sm" />
                </div>

                <!-- OID -->
                <div>
                  <label class="block text-sm font-medium text-gray-700 dark:text-gray-300">OID</label>
                  <input type="text" name="test[oid]" 
                         value={case @test_type do
                           "get" -> "1.3.6.1.2.1.1.1.0"
                           "walk" -> "1.3.6.1.2.1.1"
                           "bulk" -> "1.3.6.1.2.1.2.2.1"
                         end}
                         placeholder="Enter OID..."
                         class="mt-1 block w-full rounded-md border-gray-300 dark:border-gray-600 dark:bg-gray-700 dark:text-white shadow-sm dark:shadow-gray-800/25 focus:border-indigo-500 focus:ring-indigo-500 sm:text-sm placeholder:text-gray-400 dark:placeholder:text-gray-500" />
                  
                  <div class="mt-2 text-xs text-gray-500 dark:text-gray-400">
                    <%= case @test_type do %>
                      <% "get" -> %>
                        Common OIDs: sysDescr (1.3.6.1.2.1.1.1.0), sysUpTime (1.3.6.1.2.1.1.3.0)
                      <% "walk" -> %>
                        Walk starting from OID tree (e.g., 1.3.6.1.2.1.1 for system info)
                      <% "bulk" -> %>
                        Bulk operation starting OID (e.g., 1.3.6.1.2.1.2.2.1 for interfaces)
                    <% end %>
                  </div>
                </div>

                <%= if @test_type == "bulk" do %>
                  <div>
                    <label class="block text-sm font-medium text-gray-700 dark:text-gray-300">Bulk Size</label>
                    <input type="number" name="test[bulk_size]" value="10" min="1" max="100"
                           class="mt-1 block w-full rounded-md border-gray-300 dark:border-gray-600 dark:bg-gray-700 dark:text-white shadow-sm dark:shadow-gray-800/25 focus:border-indigo-500 focus:ring-indigo-500 sm:text-sm" />
                  </div>
                <% end %>

                <div class="flex justify-between">
                  <button type="submit" disabled={@loading}
                          class="inline-flex items-center rounded-md bg-indigo-600 px-3 py-2 text-sm font-semibold text-white shadow-sm hover:bg-indigo-500 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-indigo-600 disabled:opacity-50">
                    <%= if @loading do %>
                      <svg class="animate-spin -ml-1 mr-2 h-4 w-4 text-white" fill="none" viewBox="0 0 24 24">
                        <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
                        <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4zm2 5.291A7.962 7.962 0 014 12H0c0 3.042 1.135 5.824 3 7.938l3-2.647z"></path>
                      </svg>
                      Testing...
                    <% else %>
                      Run Test
                    <% end %>
                  </button>
                  
                  <%= if @test_results != [] do %>
                    <button type="button" phx-click="clear_results"
                            class="inline-flex items-center rounded-md bg-gray-600 px-3 py-2 text-sm font-semibold text-white shadow-sm hover:bg-gray-500">
                      Clear Results
                    </button>
                  <% end %>
                </div>
              </.form>
            <% else %>
              <div class="text-center py-8">
                <p class="text-gray-500 dark:text-gray-400">Select a running device to begin testing</p>
              </div>
            <% end %>
          </div>
        </div>

        <!-- Test Results -->
        <div class="bg-white dark:bg-gray-800 shadow dark:shadow-gray-800/25 rounded-lg">
          <div class="px-6 py-4 border-b border-gray-200 dark:border-gray-600">
            <h3 class="text-lg font-medium text-gray-900 dark:text-white">Test Results</h3>
          </div>
          
          <div class="p-6">
            <%= if @test_results == [] do %>
              <div class="text-center py-8">
                <p class="text-gray-500 dark:text-gray-400">No test results yet</p>
                <p class="text-sm text-gray-400 dark:text-gray-500 mt-1">Run a test to see results here</p>
              </div>
            <% else %>
              <div class="space-y-4 max-h-96 overflow-y-auto">
                <%= for result <- @test_results do %>
                  <div class="border border-gray-200 dark:border-gray-600 rounded-lg p-4 bg-gray-50 dark:bg-gray-700">
                    <div class="flex items-center justify-between mb-2">
                      <div class="flex items-center space-x-2">
                        <span class="text-sm font-medium text-gray-900 dark:text-white"><%= result.test_type %></span>
                        <span class={"inline-flex rounded-full px-2 text-xs font-semibold leading-5 #{result_status_class(result.status)}"}>
                          <%= result.status %>
                        </span>
                      </div>
                      <span class="text-xs text-gray-500 dark:text-gray-400">
                        <%= Calendar.strftime(result.timestamp, "%H:%M:%S") %>
                      </span>
                    </div>
                    
                    <div class="text-sm text-gray-600 dark:text-gray-300 space-y-1">
                      <div><strong>Target:</strong> <%= result.target %></div>
                      <div><strong>OID:</strong> <%= result.oid %></div>
                      <div><strong>Duration:</strong> <%= result.duration %>ms</div>
                      
                      <%= if result.status == "success" do %>
                        <%= case result.test_type do %>
                          <% "GET" -> %>
                            <div><strong>Value:</strong> <%= result.value %></div>
                          <% "WALK" -> %>
                            <div><strong>OIDs Found:</strong> <%= result.oid_count %></div>
                          <% "GETBULK" -> %>
                            <div><strong>Returned:</strong> <%= result.returned_count %>/<%= result.bulk_size %></div>
                        <% end %>
                      <% else %>
                        <div class="text-red-600 dark:text-red-400"><strong>Error:</strong> <%= result.message %></div>
                      <% end %>
                    </div>
                  </div>
                <% end %>
              </div>
            <% end %>
          </div>
        </div>
      </div>

      <!-- Quick Test Presets -->
      <div class="mt-8 bg-white dark:bg-gray-800 shadow dark:shadow-gray-800/25 rounded-lg">
        <div class="px-6 py-4 border-b border-gray-200 dark:border-gray-600">
          <h3 class="text-lg font-medium text-gray-900 dark:text-white">Quick Test Presets</h3>
        </div>
        
        <div class="p-6">
          <div class="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-4">
            <div class="border border-gray-200 dark:border-gray-600 rounded-lg p-4 bg-gray-50 dark:bg-gray-700">
              <h4 class="font-medium text-gray-900 dark:text-white">System Information</h4>
              <p class="text-sm text-gray-500 dark:text-gray-400 mt-1">Get basic system details</p>
              <p class="text-xs text-gray-400 dark:text-gray-500 mt-2">OID: 1.3.6.1.2.1.1.1.0</p>
            </div>
            
            <div class="border border-gray-200 dark:border-gray-600 rounded-lg p-4 bg-gray-50 dark:bg-gray-700">
              <h4 class="font-medium text-gray-900 dark:text-white">Interface Walk</h4>
              <p class="text-sm text-gray-500 dark:text-gray-400 mt-1">Walk all interface data</p>
              <p class="text-xs text-gray-400 dark:text-gray-500 mt-2">OID: 1.3.6.1.2.1.2</p>
            </div>
            
            <div class="border border-gray-200 dark:border-gray-600 rounded-lg p-4 bg-gray-50 dark:bg-gray-700">
              <h4 class="font-medium text-gray-900 dark:text-white">DOCSIS Information</h4>
              <p class="text-sm text-gray-500 dark:text-gray-400 mt-1">Cable modem specific data</p>
              <p class="text-xs text-gray-400 dark:text-gray-500 mt-2">OID: 1.3.6.1.2.1.10.127</p>
            </div>
          </div>
        </div>
      </div>
    </div>
    """
  end

  defp result_status_class("success"), do: "bg-green-100 dark:bg-green-900 text-green-800 dark:text-green-200"
  defp result_status_class("error"), do: "bg-red-100 dark:bg-red-900 text-red-800 dark:text-red-200"
  defp result_status_class(_), do: "bg-gray-100 dark:bg-gray-700 text-gray-800 dark:text-gray-200"
end