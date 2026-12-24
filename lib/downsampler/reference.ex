defmodule Downsampler.Reference do
  @moduledoc false
  # The backend in pure Elixir. It follows the same rules as the one in Blood, down to the order
  # of floating point operations, and shares no code with it.

  alias Downsampler.{Config, Options}
  alias Downsampler.Reference.{Columns, EveryNth, Lttb, M4, MinMax, MinMaxLttb, Series, Stretches}

  @algorithms %{every_nth: EveryNth, lttb: Lttb, m4: M4, minmax: MinMax, minmax_lttb: MinMaxLttb}

  @type problem ::
          {:x_unsorted | :x_not_finite | :y_not_finite, non_neg_integer()} | :x_too_wide

  @doc """
  Selects rows. Returns their indices and the offsets of the segments, both as packed u64.
  """
  @spec select(binary(), binary(), binary(), pos_integer(), Config.t()) ::
          {:ok, {binary(), binary()}} | {:error, problem()}
  def select(x, y, validity, target, config) do
    series = %Series{x_type: config.x_type, x: x, y: y, count: div(byte_size(y), 8)}

    with :ok <- Columns.check(series, validity) do
      stretches = Stretches.find(series, validity, config.max_gap)
      {:ok, series |> segments(stretches, target, config) |> pack()}
    end
  end

  defp segments(series, stretches, target, %{x_range: {{_, from}, {_, to}}} = config) do
    inside = Stretches.inside(stretches, series, from, to)

    if target >= count(inside),
      do: Enum.map(inside, fn {first, last} -> Enum.to_list(first..last) end),
      else: series |> run(inside, target, config) |> Stretches.group(inside)
  end

  defp segments(series, stretches, target, config) do
    total = count(stretches)

    if target >= total do
      Enum.map(stretches, fn {first, last} -> Enum.to_list(first..last) end)
    else
      minimum = Options.minimum(config.algorithm)
      groups = Stretches.bridge(stretches, series, target, minimum)
      sizes = Enum.map(groups, &{count(&1), Stretches.need(count(&1), minimum)})

      groups
      |> Enum.zip(Stretches.share(sizes, target))
      |> Enum.map(fn {group, points} -> run(series, group, points, config) end)
    end
  end

  # One stretch is a slice. Bridged ones have holes, so their rows are copied.
  defp run(series, [{first, last}], points, config) do
    if points == last - first + 1 do
      Enum.to_list(first..last)
    else
      positions = algorithm(config).run(Series.slice(series, first, last), points, config)
      Enum.map(positions, &(&1 + first))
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
