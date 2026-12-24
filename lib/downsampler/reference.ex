defmodule Downsampler.Reference do
  @moduledoc false
  # The backend in pure Elixir. It follows the same rules as the one in Blood, down to the order
  # of floating point operations, and shares no code with it.

  alias Downsampler.{Config, Options}
  alias Downsampler.Reference.{Columns, EveryNth, Lttb, M4, MinMax, MinMaxLttb, Series, Stretches}

  @algorithms %{every_nth: EveryNth, lttb: Lttb, m4: M4, minmax: MinMax, minmax_lttb: MinMaxLttb}

  @type problem ::
          {:x_unsorted | :x_not_finite | :y_not_finite, non_neg_integer()}
          | :x_too_wide
          | {:target_too_small, needed :: pos_integer(), segments :: pos_integer()}

  @doc """
  Selects rows. Returns their indices and the offsets of the segments, both as packed u64.
  """
  @spec select(binary(), binary(), binary(), pos_integer(), Config.t()) ::
          {:ok, {binary(), binary()}} | {:error, problem()}
  def select(x, y, validity, target, config) do
    series = %Series{x_type: config.x_type, x: x, y: y, count: div(byte_size(y), 8)}

    with :ok <- Columns.check(series, validity) do
      stretches = series |> Stretches.find(validity, config.max_gap) |> inside(series, config)

      with :ok <- enough(stretches, target, config),
           do: {:ok, series |> segments(stretches, target, config) |> pack()}
    end
  end

  defp inside(stretches, _, %{x_range: nil}), do: stretches

  defp inside(stretches, series, %{x_range: {{_, from}, {_, to}}}),
    do: Stretches.inside(stretches, series, from, to)

  # Strict gaps are never bridged, so the target has to be enough for all stretches.
  defp enough(_, _, %{gap_policy: :adaptive}), do: :ok

  defp enough(stretches, target, config) do
    needed = Stretches.needed(stretches, Options.minimum(config.algorithm))

    if needed > target,
      do: {:error, {:target_too_small, needed, length(stretches)}},
      else: :ok
  end

  defp segments(series, stretches, target, config) do
    if target >= count(stretches),
      do: Enum.map(stretches, fn {first, last} -> Enum.to_list(first..last) end),
      else: select_stretches(series, stretches, target, config)
  end

  defp select_stretches(series, stretches, target, %{x_range: nil} = config) do
    minimum = Options.minimum(config.algorithm)

    groups =
      if config.gap_policy == :strict,
        do: Enum.map(stretches, &[&1]),
        else: Stretches.bridge(stretches, series, target, minimum)

    sizes = Enum.map(groups, &{count(&1), Stretches.need(count(&1), minimum)})

    groups
    |> Enum.zip(Stretches.share(sizes, target))
    |> Enum.map(fn {group, points} -> run(series, group, points, config) end)
  end

  # The buckets lie over the range, and a gap cuts the one that it is in. Each cut makes one part
  # more, so there is one bucket less for each.
  defp select_stretches(series, stretches, target, %{gap_policy: :strict} = config) do
    size = Options.minimum(config.algorithm)
    buckets = max(1, div(target, size) - (length(stretches) - 1))
    for stretch <- stretches, do: part(series, stretch, buckets * size, config)
  end

  defp select_stretches(series, stretches, target, config),
    do: series |> run(stretches, target, config) |> Stretches.group(stretches)

  # One stretch is a slice. Bridged ones have holes, so their rows are copied.
  defp run(series, [{first, last}], points, config) do
    if points == last - first + 1 do
      Enum.to_list(first..last)
    else
      part(series, {first, last}, points, config)
    end
  end

  defp run(series, stretches, points, config) do
    rows = Enum.flat_map(stretches, fn {first, last} -> Enum.to_list(first..last) end)

    if points == count(stretches) do
      rows
    else
      positions = algorithm(config).run(Series.pick(series, rows), points, config)
      at_positions(rows, positions, 0)
    end
  end

  defp part(series, {first, last}, points, config) do
    positions = algorithm(config).run(Series.slice(series, first, last), points, config)
    Enum.map(positions, &(&1 + first))
  end

  defp at_positions(_, [], _), do: []

  defp at_positions([row | rows], [at | rest], at),
    do: [row | at_positions(rows, rest, at + 1)]

  defp at_positions([_ | rows], positions, at), do: at_positions(rows, positions, at + 1)

  defp algorithm(config), do: Map.fetch!(@algorithms, config.algorithm)

  defp count(stretches), do: stretches |> Enum.map(&Stretches.rows/1) |> Enum.sum()

  defp pack(segments) do
    {offsets, _} =
      Enum.reduce(segments, {<<0::little-64>>, 0}, fn segment, {acc, at} ->
        at = at + length(segment)
        {<<acc::binary, at::little-64>>, at}
      end)

    {for(segment <- segments, row <- segment, into: <<>>, do: <<row::little-64>>), offsets}
  end
end
