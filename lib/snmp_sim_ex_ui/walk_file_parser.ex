defmodule SnmpSimExUi.WalkFileParser do
  @moduledoc """
  Parser for SNMP walk files in various formats (.walk, .snmpwalk, etc.)
  """

  def parse(content) when is_binary(content) do
    lines = String.split(content, ["\n", "\r\n"], trim: true)
    
    {oids, errors} = 
      lines
      |> Enum.with_index(1)
      |> Enum.reduce({[], []}, fn {line, line_num}, {oids_acc, errors_acc} ->
        case parse_line(line) do
          {:ok, oid_data} -> {[oid_data | oids_acc], errors_acc}
          {:error, reason} -> {oids_acc, [{line_num, reason} | errors_acc]}
          :skip -> {oids_acc, errors_acc}
        end
      end)

    %{
      oids: Enum.reverse(oids),
      errors: Enum.reverse(errors),
      total_lines: length(lines),
      parsed_oids: length(oids),
      error_count: length(errors)
    }
  end

  defp parse_line(line) do
    line = String.trim(line)
    
    cond do
      line == "" -> :skip
      String.starts_with?(line, "#") -> :skip
      String.starts_with?(line, "//") -> :skip
      true -> parse_oid_line(line)
    end
  end

  defp parse_oid_line(line) do
    # Handle various SNMP walk formats:
    # Format 1: OID = TYPE: VALUE
    # Format 2: OID TYPE VALUE  
    # Format 3: .1.3.6.1.2.1.1.1.0 = STRING: "description"
    
    cond do
      String.contains?(line, " = ") ->
        parse_equals_format(line)
      
      String.match?(line, ~r/^\.?\d+(\.\d+)*\s+\w+\s+.*/) ->
        parse_space_format(line)
      
      true ->
        {:error, "Unknown line format"}
    end
  end

  defp parse_equals_format(line) do
    case String.split(line, " = ", parts: 2) do
      [oid_part, value_part] ->
        oid = String.trim(oid_part)
        
        case String.split(value_part, ": ", parts: 2) do
          [type, value] ->
            {:ok, {normalize_oid(oid), String.trim(type), parse_value(String.trim(value))}}
          [type_value] ->
            # Handle cases where there's no ": " separator
            case extract_type_value(type_value) do
              {type, value} -> {:ok, {normalize_oid(oid), type, value}}
              :error -> {:error, "Could not parse type and value"}
            end
        end
      _ ->
        {:error, "Could not split on ' = '"}
    end
  end

  defp parse_space_format(line) do
    # Split on whitespace, expecting: OID TYPE VALUE...
    parts = String.split(line, ~r/\s+/, parts: 3)
    
    case parts do
      [oid, type, value] ->
        {:ok, {normalize_oid(oid), type, parse_value(value)}}
      [oid, type] ->
        {:ok, {normalize_oid(oid), type, ""}}
      _ ->
        {:error, "Invalid space-separated format"}
    end
  end

  defp extract_type_value(type_value) do
    # Try to extract type from common patterns
    cond do
      String.starts_with?(type_value, "STRING") ->
        value = String.replace(type_value, ~r/^STRING\s*/, "")
        {"STRING", parse_value(value)}
      
      String.starts_with?(type_value, "INTEGER") ->
        value = String.replace(type_value, ~r/^INTEGER\s*/, "")
        {"INTEGER", parse_value(value)}
      
      String.starts_with?(type_value, "Counter32") ->
        value = String.replace(type_value, ~r/^Counter32\s*/, "")
        {"Counter32", parse_value(value)}
      
      String.starts_with?(type_value, "Gauge32") ->
        value = String.replace(type_value, ~r/^Gauge32\s*/, "")
        {"Gauge32", parse_value(value)}
      
      String.starts_with?(type_value, "TimeTicks") ->
        value = String.replace(type_value, ~r/^TimeTicks\s*/, "")
        {"TimeTicks", parse_value(value)}
      
      String.starts_with?(type_value, "OID") ->
        value = String.replace(type_value, ~r/^OID\s*/, "")
        {"OID", parse_value(value)}
      
      true ->
        :error
    end
  end

  defp normalize_oid(oid) do
    # Remove leading dot if present and ensure it's a valid OID
    oid
    |> String.trim()
    |> String.trim_leading(".")
    |> String.trim()
  end

  defp parse_value(value) do
    value = String.trim(value)
    
    cond do
      # Quoted string
      String.starts_with?(value, "\"") && String.ends_with?(value, "\"") ->
        String.slice(value, 1..-2)
      
      # Hex string
      String.starts_with?(value, "Hex-STRING: ") ->
        hex_value = String.replace_leading(value, "Hex-STRING: ", "")
        {:hex, hex_value}
      
      # Numeric value
      String.match?(value, ~r/^\d+$/) ->
        case Integer.parse(value) do
          {int_val, ""} -> int_val
          _ -> value
        end
      
      # Counter with units (e.g., "(12345) 1 day, 2:34:56.78")
      String.contains?(value, "(") && String.contains?(value, ")") ->
        case Regex.run(~r/\((\d+)\)/, value) do
          [_, number] -> String.to_integer(number)
          _ -> value
        end
      
      true ->
        value
    end
  end

  def validate_walk_file(content) do
    parsed = parse(content)
    
    errors = []
    
    errors = if parsed.parsed_oids == 0 do
      ["No valid OIDs found in file" | errors]
    else
      errors
    end
    
    errors = if parsed.error_count > parsed.total_lines / 2 do
      ["Too many parsing errors (#{parsed.error_count}/#{parsed.total_lines})" | errors]
    else
      errors
    end
    
    case errors do
      [] -> {:ok, parsed}
      errors -> {:error, errors}
    end
  end

  def get_oid_statistics(parsed_data) do
    oids = parsed_data[:oids] || []
    
    type_counts = 
      oids
      |> Enum.group_by(fn {_oid, type, _value} -> type end)
      |> Enum.map(fn {type, list} -> {type, length(list)} end)
      |> Enum.into(%{})
    
    %{
      total_oids: length(oids),
      type_distribution: type_counts,
      unique_prefixes: get_unique_prefixes(oids),
      coverage_analysis: analyze_mib_coverage(oids)
    }
  end

  defp get_unique_prefixes(oids) do
    oids
    |> Enum.map(fn {oid, _type, _value} -> 
      oid
      |> String.split(".")
      |> Enum.take(6)  # Take first 6 components for prefix analysis
      |> Enum.join(".")
    end)
    |> Enum.uniq()
    |> length()
  end

  defp analyze_mib_coverage(oids) do
    common_mibs = %{
      "1.3.6.1.2.1.1" => "System",
      "1.3.6.1.2.1.2" => "Interfaces", 
      "1.3.6.1.2.1.10.127" => "DOCSIS",
      "1.3.6.1.4.1.9" => "Cisco",
      "1.3.6.1.4.1.4491" => "CableLabs"
    }
    
    coverage = 
      Enum.reduce(common_mibs, %{}, fn {prefix, name}, acc ->
        count = Enum.count(oids, fn {oid, _type, _value} ->
          String.starts_with?(oid, prefix)
        end)
        Map.put(acc, name, count)
      end)
    
    coverage
  end
end