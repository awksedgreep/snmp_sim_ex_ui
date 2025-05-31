defmodule SnmpSimExUi.Scheduler.CronParser do
  @moduledoc """
  Simple cron expression parser for scheduling jobs
  Format: minute hour day_of_month month day_of_week
  """

  def valid?(cron_expression) do
    case parse(cron_expression) do
      {:ok, _} -> true
      {:error, _} -> false
    end
  end

  def next_run_time(cron_expression, from_time \\ DateTime.utc_now()) do
    case parse(cron_expression) do
      {:ok, cron_parts} -> 
        calculate_next_run(cron_parts, from_time)
      {:error, reason} -> 
        {:error, reason}
    end
  end

  defp parse(cron_expression) do
    parts = String.split(cron_expression, " ")
    
    if length(parts) != 5 do
      {:error, "Cron expression must have 5 parts: minute hour day_of_month month day_of_week"}
    else
      [minute, hour, day_of_month, month, day_of_week] = parts
      
      with {:ok, minute_spec} <- parse_field(minute, 0, 59),
           {:ok, hour_spec} <- parse_field(hour, 0, 23),
           {:ok, day_spec} <- parse_field(day_of_month, 1, 31),
           {:ok, month_spec} <- parse_field(month, 1, 12),
           {:ok, dow_spec} <- parse_field(day_of_week, 0, 6) do
        
        {:ok, %{
          minute: minute_spec,
          hour: hour_spec,
          day_of_month: day_spec,
          month: month_spec,
          day_of_week: dow_spec
        }}
      else
        {:error, reason} -> {:error, reason}
      end
    end
  end

  defp parse_field("*", _min, _max), do: {:ok, :any}
  
  defp parse_field(field, min, max) when is_binary(field) do
    cond do
      String.contains?(field, "/") ->
        parse_step_field(field, min, max)
      
      String.contains?(field, "-") ->
        parse_range_field(field, min, max)
      
      String.contains?(field, ",") ->
        parse_list_field(field, min, max)
      
      true ->
        parse_single_field(field, min, max)
    end
  end

  defp parse_step_field(field, min, max) do
    case String.split(field, "/") do
      ["*", step] ->
        case Integer.parse(step) do
          {step_val, ""} when step_val > 0 and step_val <= max ->
            {:ok, {:step, min, max, step_val}}
          _ ->
            {:error, "Invalid step value: #{step}"}
        end
      
      [range, step] ->
        with {:ok, {range_min, range_max}} <- parse_range(range, min, max),
             {step_val, ""} <- Integer.parse(step),
             true <- step_val > 0 and step_val <= max do
          {:ok, {:step, range_min, range_max, step_val}}
        else
          _ -> {:error, "Invalid step field: #{field}"}
        end
      
      _ ->
        {:error, "Invalid step field: #{field}"}
    end
  end

  defp parse_range_field(field, min, max) do
    case parse_range(field, min, max) do
      {:ok, {range_min, range_max}} ->
        {:ok, {:range, range_min, range_max}}
      {:error, reason} ->
        {:error, reason}
    end
  end

  defp parse_list_field(field, min, max) do
    values = String.split(field, ",")
    
    parsed_values = Enum.map(values, fn value ->
      case Integer.parse(String.trim(value)) do
        {int_val, ""} when int_val >= min and int_val <= max ->
          int_val
        _ ->
          :error
      end
    end)
    
    if Enum.any?(parsed_values, &(&1 == :error)) do
      {:error, "Invalid list field: #{field}"}
    else
      {:ok, {:list, parsed_values}}
    end
  end

  defp parse_single_field(field, min, max) do
    case Integer.parse(field) do
      {int_val, ""} when int_val >= min and int_val <= max ->
        {:ok, {:single, int_val}}
      _ ->
        {:error, "Invalid field value: #{field}"}
    end
  end

  defp parse_range(range_str, min, max) do
    case String.split(range_str, "-") do
      [start_str, end_str] ->
        with {start_val, ""} <- Integer.parse(String.trim(start_str)),
             {end_val, ""} <- Integer.parse(String.trim(end_str)),
             true <- start_val >= min and start_val <= max,
             true <- end_val >= min and end_val <= max,
             true <- start_val <= end_val do
          {:ok, {start_val, end_val}}
        else
          _ -> {:error, "Invalid range: #{range_str}"}
        end
      
      _ ->
        {:error, "Invalid range format: #{range_str}"}
    end
  end

  defp calculate_next_run(cron_parts, from_time) do
    # Start with the next minute
    next_time = from_time
                |> DateTime.add(60, :second)
                |> DateTime.truncate(:second)
                |> Map.put(:second, 0)
    
    find_next_match(cron_parts, next_time, 0)
  end

  defp find_next_match(_cron_parts, _time, attempts) when attempts > 366 do
    {:error, "Could not find next run time within a year"}
  end

  defp find_next_match(cron_parts, time, attempts) do
    if matches_cron?(cron_parts, time) do
      {:ok, time}
    else
      next_time = DateTime.add(time, 60, :second)
      find_next_match(cron_parts, next_time, attempts + 1)
    end
  end

  defp matches_cron?(cron_parts, time) do
    matches_field?(cron_parts.minute, time.minute) and
    matches_field?(cron_parts.hour, time.hour) and
    matches_field?(cron_parts.day_of_month, time.day) and
    matches_field?(cron_parts.month, time.month) and
    matches_field?(cron_parts.day_of_week, Date.day_of_week(time, :sunday))
  end

  defp matches_field?(:any, _value), do: true
  
  defp matches_field?({:single, target}, value), do: target == value
  
  defp matches_field?({:list, values}, value), do: value in values
  
  defp matches_field?({:range, min_val, max_val}, value) do
    value >= min_val and value <= max_val
  end
  
  defp matches_field?({:step, range_min, range_max, step}, value) do
    value >= range_min and value <= range_max and rem(value - range_min, step) == 0
  end
end