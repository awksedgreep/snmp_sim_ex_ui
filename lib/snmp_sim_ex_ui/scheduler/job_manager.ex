defmodule SnmpSimExUi.Scheduler.JobManager do
  @moduledoc """
  Manages scheduled jobs using Quantum scheduler with database persistence
  """

  use GenServer
  require Logger

  alias SnmpSimExUi.Scheduler
  alias SnmpSimExUi.Scheduler.Job

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def create_job(job_params) do
    GenServer.call(__MODULE__, {:create_job, job_params})
  end

  def cancel_job(job_id) do
    GenServer.call(__MODULE__, {:cancel_job, job_id})
  end

  def list_jobs do
    GenServer.call(__MODULE__, :list_jobs)
  end

  def get_job_history(job_id) do
    GenServer.call(__MODULE__, {:get_job_history, job_id})
  end

  def record_execution(job_type, target, result) do
    GenServer.cast(__MODULE__, {:record_execution, job_type, target, result})
  end

  ## GenServer Callbacks

  def init(_opts) do
    state = %{
      jobs: %{},
      execution_history: %{}
    }
    
    {:ok, state}
  end

  def handle_call({:create_job, job_params}, _from, state) do
    case create_and_schedule_job(job_params) do
      {:ok, job} ->
        new_state = %{state | jobs: Map.put(state.jobs, job.id, job)}
        Logger.info("Created and scheduled job: #{job.name} (#{job.id})")
        {:reply, {:ok, job}, new_state}
      
      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  def handle_call({:cancel_job, job_id}, _from, state) do
    case Map.get(state.jobs, job_id) do
      nil ->
        {:reply, {:error, "Job not found"}, state}
      
      job ->
        # Remove from Quantum scheduler
        Scheduler.delete_job(String.to_atom(job_id))
        
        updated_job = %{job | status: "cancelled"}
        new_state = %{state | jobs: Map.put(state.jobs, job_id, updated_job)}
        
        Logger.info("Cancelled job: #{job.name} (#{job_id})")
        {:reply, {:ok, updated_job}, new_state}
    end
  end

  def handle_call(:list_jobs, _from, state) do
    jobs = Map.values(state.jobs)
    {:reply, jobs, state}
  end

  def handle_call({:get_job_history, job_id}, _from, state) do
    history = Map.get(state.execution_history, job_id, [])
    {:reply, history, state}
  end

  def handle_cast({:record_execution, job_type, target, result}, state) do
    # Find the job that matches this execution
    matching_job = Enum.find(state.jobs, fn {_id, job} ->
      job.type == job_type and job.target == target
    end)
    
    case matching_job do
      {job_id, job} ->
        # Update job statistics
        updated_job = %{job |
          last_run: result.executed_at,
          run_count: job.run_count + 1,
          error_count: if(result.status == "error", do: job.error_count + 1, else: job.error_count)
        }
        
        # Add to execution history
        history_entry = %{
          timestamp: result.executed_at,
          status: result.status,
          message: result.message,
          details: result[:details]
        }
        
        current_history = Map.get(state.execution_history, job_id, [])
        updated_history = [history_entry | current_history] |> Enum.take(50)  # Keep last 50 executions
        
        new_state = %{state |
          jobs: Map.put(state.jobs, job_id, updated_job),
          execution_history: Map.put(state.execution_history, job_id, updated_history)
        }
        
        {:noreply, new_state}
      
      nil ->
        {:noreply, state}
    end
  end

  ## Private Functions

  defp create_and_schedule_job(params) do
    with {:ok, job} <- build_job(params),
         {:ok, quantum_job} <- schedule_with_quantum(job) do
      {:ok, job}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  defp build_job(params) do
    job = %Job{
      id: generate_job_id(),
      name: params["name"] || params[:name],
      type: params["type"] || params[:type],
      schedule: params["schedule"] || params[:schedule],
      target: params["target"] || params[:target],
      config: params["config"] || params[:config] || %{},
      status: "active",
      created_at: DateTime.utc_now(),
      last_run: nil,
      run_count: 0,
      error_count: 0
    }
    
    case validate_job(job) do
      :ok -> {:ok, job}
      {:error, reason} -> {:error, reason}
    end
  end

  defp validate_job(job) do
    cond do
      is_nil(job.name) or job.name == "" ->
        {:error, "Job name is required"}
      
      job.type not in Job.job_types() ->
        {:error, "Invalid job type. Must be one of: #{Enum.join(Job.job_types(), ", ")}"}
      
      is_nil(job.schedule) or job.schedule == "" ->
        {:error, "Schedule is required"}
      
      is_nil(job.target) or job.target == "" ->
        {:error, "Target is required"}
      
      true ->
        :ok
    end
  end

  defp schedule_with_quantum(job) do
    job_atom = String.to_atom(job.id)
    
    try do
      # Create the job function based on type
      job_function = create_job_function(job.type, job.target, job.config)
      
      # Add the job to Quantum
      Scheduler.new_job()
      |> Quantum.Job.set_name(job_atom)
      |> Quantum.Job.set_schedule(Crontab.CronExpression.Parser.parse!(job.schedule))
      |> Quantum.Job.set_task(job_function)
      |> Scheduler.add_job()
      
      Logger.info("Scheduled job with Quantum: #{job.name} - #{job.schedule}")
      {:ok, job}
    rescue
      error ->
        Logger.error("Failed to schedule job with Quantum: #{inspect(error)}")
        {:error, "Invalid cron expression or job configuration"}
    end
  end

  defp create_job_function(job_type, target, config) do
    case job_type do
      "start_devices" ->
        fn -> Scheduler.execute_start_devices(target, config) end
      
      "stop_devices" ->
        fn -> Scheduler.execute_stop_devices(target, config) end
      
      "restart_devices" ->
        fn -> Scheduler.execute_restart_devices(target, config) end
      
      "scale_group" ->
        fn -> Scheduler.execute_scale_group(target, config) end
      
      "health_check" ->
        fn -> Scheduler.execute_health_check(target, config) end
      
      "cleanup" ->
        fn -> Scheduler.execute_cleanup(target, config) end
      
      _ ->
        fn -> Logger.error("Unknown job type: #{job_type}") end
    end
  end

  defp generate_job_id do
    :crypto.strong_rand_bytes(8) |> Base.encode16(case: :lower)
  end
end