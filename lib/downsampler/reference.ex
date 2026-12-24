defmodule Downsampler.Reference do
  @moduledoc false
  # The backend in pure Elixir. It follows the same rules as the one in Blood, down to the order
  # of floating point operations, and shares no code with it.

  alias Downsampler.{Config, Options}
  alias Downsampler.Reference.{Columns, EveryNth, Lttb, M4, MinMax, MinMaxLttb}
  alias Downsampler.Reference.{Multivariate, Series, Stretches}

  @algorithms %{every_nth: EveryNth, lttb: Lttb, m4: M4, minmax: MinMax, minmax_lttb: MinMaxLttb}

  @type problem ::
          {:x_unsorted | :x_not_finite | :y_not_finite, non_neg_integer()}
          | :x_too_wide
          | {:target_too_small, needed :: pos_integer(), segments :: pos_integer()}
          | {:column_not_finite, column :: non_neg_integer(), row :: non_neg_integer()}
          | {:index_too_large, position :: non_neg_integer(), index :: non_neg_integer()}

  @doc """
  Selects rows. Returns their indices and the offsets of the segments, both as packed u64.
  """
  @spec select(binary(), binary(), binary(), pos_integer(), Config.t()) ::
          {:ok, {binary(), binary()}} | {:error, problem()}
  def select(x, y, validity, target, config) do
    series = %Series{x_type: config.x_type, x: x, y: y, count: div(byte_size(y), 8)}

    with :ok <- Columns.check(series, validity), do: plan(series, validity, target, config)
  end

  @doc "Like `select/5`, with the x and y of the selected rows instead of their indices."
  @spec downsample(binary(), binary(), binary(), pos_integer(), Config.t()) ::
          {:ok, {binary(), binary(), binary()}} | {:error, problem()}
  def downsample(x, y, validity, target, config) do
    with {:ok, {indices, offsets}} <- select(x, y, validity, target, config),
         {:ok, selected_y} <- gather(y, indices),
         {:ok, selected_x} <-
           if(config.x_type == :index, do: {:ok, indices}, else: gather(x, indices)),
         do: {:ok, {selected_x, selected_y, offsets}}
  end

  @doc """
  Selects rows for all columns together. Returns their indices, or with `gather?` their x and the
  values of each column, and the offsets of the segments.
  """
  @spec select_many(binary(), [binary()], binary(), pos_integer(), Config.t(), map(), boolean()) ::
          {:ok, {binary(), [binary()], binary()}} | {:error, problem()}
  def select_many(x, ys, validity, target, config, blend, gather?) do
    count = div(byte_size(x), 8)
    series = %Series{x_type: config.x_type, x: x, y: hd(ys), count: count, ys: ys, blend: blend}

    with :ok <- Columns.check_many(series, validity),
         {:ok, {indices, offsets}} <- plan(series, validity, target, config) do
      if gather? do
        [x | ys] = for column <- [x | ys], do: column |> gather(indices) |> elem(1)
        {:ok, {x, ys, offsets}}
      else
        {:ok, {indices, [], offsets}}
      end
    end
  end

  @doc "Copies the 8 bytes at each index."
  @spec gather(binary(), binary()) :: {:ok, binary()} | {:error, problem()}
  def gather(values, indices) do
    with :ok <- in_range(indices, div(byte_size(values), 8), 0),
         do:
           {:ok,
            for(<<at::little-64 <- indices>>, into: <<>>, do: binary_part(values, at * 8, 8))}
  end

  defp in_range(<<at::little-64, rest::binary>>, rows, position) when at < rows,
    do: in_range(rest, rows, position + 1)

  defp in_range(<<>>, _, _), do: :ok

  defp in_range(<<at::little-64, _::binary>>, _, position),
    do: {:error, {:index_too_large, position, at}}

  @doc "One mask for the rows that both have."
  @spec both(binary(), binary()) :: binary()
  def both(a, b),
    do:
      for(
        {a, b} <- Enum.zip(:binary.bin_to_list(a), :binary.bin_to_list(b)),
        into: <<>>,
        do: <<if(a != 0 and b != 0, do: 1, else: 0)>>
      )

  defp plan(series, validity, target, config) do
    stretches = series |> Stretches.find(validity, config.max_gap) |> inside(series, config)

    with :ok <- enough(stretches, target, config),
         do: {:ok, series |> segments(stretches, target, config) |> pack()}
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
      positions = run_algorithm(Series.pick(series, rows), points, config)
      at_positions(rows, positions, 0)
    end
  end

  defp part(series, {first, last}, points, config) do
    positions = series |> Series.slice(first, last) |> run_algorithm(points, config)
    Enum.map(positions, &(&1 + first))
  end

  defp at_positions(_, [], _), do: []

  defp at_positions([row | rows], [at | rest], at),
    do: [row | at_positions(rows, rest, at + 1)]

  defp at_positions([_ | rows], positions, at), do: at_positions(rows, positions, at + 1)

  defp run_algorithm(%{ys: []} = series, points, config),
    do: Map.fetch!(@algorithms, config.algorithm).run(series, points, config)

  defp run_algorithm(series, points, config), do: Multivariate.run(series, points, config)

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
