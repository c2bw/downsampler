defmodule Downsampler.Options do
  @moduledoc false

  alias Downsampler.Config

  @minimum %{every_nth: 1, lttb: 2, minmax: 2, minmax_lttb: 2, m4: 4}

  # Options that only some algorithms take.
  @specific %{
    bucket_by: [:minmax, :m4, :minmax_lttb],
    preselection_ratio: [:minmax_lttb],
    x_range: [:minmax, :m4]
  }

  @i64_min -(2 ** 63)
  @i64_max 2 ** 63 - 1
  @u32_max 2 ** 32 - 1

  @doc "The smallest target of an algorithm."
  def minimum(algorithm), do: Map.fetch!(@minimum, algorithm)

  @doc "Checks the target and the options. Returns the configuration and the backend."
  @spec build!(term(), :index | :i64 | :f64, term()) :: {Config.t(), :auto | :blood | :elixir}
  def build!(target, x_type, opts) do
    if not Keyword.keyword?(opts) do
      raise ArgumentError, "options must be a keyword list, got: #{inspect(opts)}"
    end

    {algorithm, opts} = Keyword.pop(opts, :algorithm, :minmax_lttb)
    {backend, opts} = Keyword.pop(opts, :backend, :auto)
    one_of!(:algorithm, algorithm, Map.keys(@minimum))
    one_of!(:backend, backend, [:auto, :blood, :elixir])
    target!(target, algorithm)

    config =
      Enum.reduce(opts, %Config{algorithm: algorithm, x_type: x_type}, fn {name, value}, config ->
        applies!(name, algorithm)
        put!(config, name, value)
      end)

    {config, backend}
  end

  @doc "The options of `minimum_target`, whose answer is about strict gaps only."
  def strict!(opts) do
    if not Keyword.keyword?(opts) do
      raise ArgumentError, "options must be a keyword list, got: #{inspect(opts)}"
    end

    if Keyword.get(opts, :gap_policy, :strict) != :strict do
      raise ArgumentError, "minimum_target takes no :gap_policy other than :strict"
    end

    Keyword.put(opts, :gap_policy, :strict)
  end

  @doc "Takes the functions `:x` and `:y` out of the options."
  @spec functions!(term()) :: {function() | nil, function() | nil, term()}
  def functions!(opts) do
    if Keyword.keyword?(opts) do
      {x, opts} = Keyword.pop(opts, :x)
      {y, opts} = Keyword.pop(opts, :y)

      for {name, function} <- [x: x, y: y], function != nil, not is_function(function, 1) do
        raise ArgumentError,
              "#{inspect(name)} must be a function of one row, got: #{inspect(function)}"
      end

      if x != nil and y == nil, do: raise(ArgumentError, "the option :x needs :y as well")
      {x, y, opts}
    else
      {nil, nil, opts}
    end
  end

  @doc "Checks what `Downsampler.stream/3` takes. Returns `:max_gap`, `:x` and `:y`."
  def stream!(size, opts) do
    if not (is_number(size) and size >= 1 and size <= @u32_max) do
      raise ArgumentError,
            "the bucket size must be a number from 1 to #{@u32_max}, got: #{inspect(size)}"
    end

    {x, y, opts} = functions!(opts)

    if not Keyword.keyword?(opts) do
      raise ArgumentError, "options must be a keyword list, got: #{inspect(opts)}"
    end

    {max_gap, opts} = Keyword.pop(opts, :max_gap)

    if max_gap != nil and not (is_number(max_gap) and max_gap > 0) do
      raise ArgumentError, ":max_gap must be a positive number, got: #{inspect(max_gap)}"
    end

    with [{name, _} | _] <- opts, do: raise(ArgumentError, "unknown option #{inspect(name)}")
    {max_gap, x, y}
  end

  defp target!(target, algorithm) do
    minimum = minimum(algorithm)

    cond do
      not is_integer(target) ->
        raise ArgumentError, "the target must be an integer, got: #{inspect(target)}"

      target < minimum ->
        raise ArgumentError, "#{algorithm} needs a target of at least #{minimum}, got: #{target}"

      true ->
        :ok
    end
  end

  defp applies!(name, algorithm) do
    case @specific do
      %{^name => algorithms} ->
        if algorithm not in algorithms do
          raise ArgumentError, "the option #{inspect(name)} does not apply to #{algorithm}"
        end

      _ ->
        :ok
    end
  end

  defp put!(config, :bucket_by, value) do
    one_of!(:bucket_by, value, [:x, :count])
    %{config | bucket_by: value}
  end

  defp put!(config, :gap_policy, value) do
    one_of!(:gap_policy, value, [:adaptive, :strict])
    %{config | gap_policy: value}
  end

  defp put!(config, :preselection_ratio, value) do
    if not (is_integer(value) and value in 2..@u32_max) do
      raise ArgumentError,
            ":preselection_ratio must be an integer of at least 2, got: #{inspect(value)}"
    end

    %{config | ratio: value}
  end

  # An optional setting can be passed on as it is: nil is the same as no option.
  defp put!(config, name, nil) when name in [:max_gap, :x_range], do: config

  defp put!(config, :max_gap, value) do
    with {:ok, limit} <- limit(value, config.x_type), true <- value > 0 do
      %{config | max_gap: limit}
    else
      _ ->
        raise ArgumentError,
              ":max_gap must be a positive #{type_name(config.x_type)}, got: #{inspect(value)}"
    end
  end

  defp put!(config, :x_range, value) do
    with {from, to} <- value,
         {:ok, first} <- limit(from, config.x_type),
         {:ok, last} <- limit(to, config.x_type),
         true <- from <= to and width?(first, last) do
      %{config | x_range: {first, last}}
    else
      _ ->
        raise ArgumentError,
              ":x_range must be {from, to} with from <= to, both #{type_name(config.x_type)}" <>
                " and not further apart than an i64 can hold, got: #{inspect(value)}"
    end
  end

  defp put!(_config, name, _value) when name in [:x, :y] do
    raise ArgumentError, "the option #{inspect(name)} applies to a list of rows, not to columns"
  end

  defp put!(_config, name, _value), do: raise(ArgumentError, "unknown option #{inspect(name)}")

  defp width?({:i64, from}, {:i64, to}), do: to - from <= @i64_max
  defp width?({:f64, _}, {:f64, _}), do: true

  defp limit(value, :f64) when is_number(value) do
    {:ok, {:f64, value / 1}}
  rescue
    ArithmeticError -> :error
  end

  defp limit(value, type) when type != :f64 and is_integer(value) and value in @i64_min..@i64_max,
    do: {:ok, {:i64, value}}

  defp limit(_, _), do: :error

  defp type_name(:f64), do: "number"
  defp type_name(_), do: "integer (as x has integers)"

  defp one_of!(name, value, allowed) do
    if value not in allowed do
      raise ArgumentError,
            "#{inspect(name)} must be one of #{Enum.map_join(allowed, ", ", &inspect/1)}, " <>
              "got: #{inspect(value)}"
    end
  end
end
