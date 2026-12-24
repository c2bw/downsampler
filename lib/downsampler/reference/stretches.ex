defmodule Downsampler.Reference.Stretches do
  @moduledoc false
  # A stretch is a run of present rows without a gap, as {first, last}. Bridging makes groups of
  # stretches, and each group gets a share of the target.

  alias Downsampler.Reference.Series

  @doc "The stretches of the data, in order."
  def find(%{count: 0}, _, _), do: []

  def find(series, validity, max_gap) do
    series
    |> present(validity)
    |> Enum.flat_map(&split_at_jumps(series, &1, max_gap))
  end

  defp present(%{count: count}, <<>>), do: [{0, count - 1}]
  defp present(_, validity), do: present(validity, 0, nil, [])

  defp present(<<0, rest::binary>>, row, nil, acc), do: present(rest, row + 1, nil, acc)

  defp present(<<0, rest::binary>>, row, first, acc),
    do: present(rest, row + 1, nil, [{first, row - 1} | acc])

  defp present(<<_, rest::binary>>, row, first, acc),
    do: present(rest, row + 1, first || row, acc)

  defp present(<<>>, _, nil, acc), do: Enum.reverse(acc)
  defp present(<<>>, row, first, acc), do: Enum.reverse(acc, [{first, row - 1}])

  defp split_at_jumps(_, stretch, nil), do: [stretch]

  defp split_at_jumps(series, {first, last}, {_, max_gap}) do
    limit = if series.x_type == :f64, do: max_gap * 0.5, else: max_gap
    jumps(series, first + 1, last, first, limit, [])
  end

  defp jumps(_, row, last, first, _, acc) when row > last, do: Enum.reverse(acc, [{first, last}])

  defp jumps(series, row, last, first, limit, acc) do
    if distance(series, row - 1, row) > limit,
      do: jumps(series, row + 1, last, row, limit, [{first, row - 1} | acc]),
      else: jumps(series, row + 1, last, first, limit, acc)
  end

  # Half of it for floats, as the whole could overflow.
  defp distance(%{x_type: :f64} = series, from, to),
    do: Series.x(series, to) * 0.5 - Series.x(series, from) * 0.5

  defp distance(series, from, to), do: Series.x(series, to) - Series.x(series, from)

  @doc """
  Bridges the shortest gaps until the others cost at most half of the target: that many points more
  than one stretch without gaps would need. The rest is then left for long stretches. Gaps of the
  same length are bridged together. Returns lists of stretches.
  """
  def bridge(stretches, series, target, minimum) do
    needs = needed(stretches, minimum)
    without_gaps = stretches |> Enum.map(&rows/1) |> Enum.sum() |> need(minimum)
    limit = min(target, without_gaps + div(target, 2))

    if needs <= limit do
      Enum.map(stretches, &[&1])
    else
      gaps =
        stretches
        |> Enum.zip(tl(stretches))
        |> Enum.map(fn {{_, last}, {first, _}} -> distance(series, last, first) end)

      longest = longest_bridged(stretches, gaps, needs, limit, minimum)
      join(stretches, gaps, longest)
    end
  end

  # Joins neighbours, shortest gap first. The joined ones are known by their ends: `starts` has
  # the {start, rows} of the group that ends at a stretch, `ends` the {end, rows} of the one that
  # starts there.
  defp longest_bridged(stretches, gaps, needs, limit, minimum) do
    counts = stretches |> Enum.map(&rows/1) |> Enum.with_index()
    starts = Map.new(counts, fn {rows, at} -> {at, {at, rows}} end)
    gaps = gaps |> Enum.with_index() |> Enum.sort()
    longest_bridged(gaps, starts, starts, needs, limit, minimum, nil)
  end

  defp longest_bridged([{length, at} | rest], starts, ends, needs, limit, minimum, previous)
       when needs > limit or length == previous do
    {start, left} = Map.fetch!(starts, at)
    {stop, right} = Map.fetch!(ends, at + 1)
    joined = left + right
    needs = needs - need(left, minimum) - need(right, minimum) + need(joined, minimum)
    starts = Map.put(starts, stop, {start, joined})
    ends = Map.put(ends, start, {stop, joined})
    longest_bridged(rest, starts, ends, needs, limit, minimum, length)
  end

  defp longest_bridged(_, _, _, _, _, _, previous), do: previous

  defp join([first | rest], gaps, longest) do
    rest
    |> Enum.zip(gaps)
    |> Enum.chunk_while(
      [first],
      fn {stretch, gap}, group ->
        if gap <= longest,
          do: {:cont, [stretch | group]},
          else: {:cont, Enum.reverse(group), [stretch]}
      end,
      &{:cont, Enum.reverse(&1), nil}
    )
  end

  @doc """
  Shares the target between groups given as {rows, need}: first what each needs, then the rest in
  proportion to the rows that are left, by largest remainder, the earliest first.
  """
  def share(groups, target) do
    spare = target - (groups |> Enum.map(&elem(&1, 1)) |> Enum.sum())
    left = groups |> Enum.map(fn {rows, need} -> rows - need end) |> Enum.sum()

    if left == 0 do
      Enum.map(groups, &elem(&1, 1))
    else
      parts = for {rows, need} <- groups, do: {need, spare * (rows - need)}
      given = parts |> Enum.map(fn {_, part} -> div(part, left) end) |> Enum.sum()

      extra =
        parts
        |> Enum.with_index(fn {_, part}, at -> {-rem(part, left), at} end)
        |> Enum.sort()
        |> Enum.take(spare - given)
        |> MapSet.new(&elem(&1, 1))

      Enum.with_index(parts, fn {need, part}, at ->
        need + div(part, left) + if(at in extra, do: 1, else: 0)
      end)
    end
  end

  @doc "The parts of the stretches with x from `from` to `to`."
  def inside(stretches, series, from, to) do
    first = position(series, 0, series.count, &(&1 < from))
    last = position(series, first, series.count, &(&1 <= to)) - 1

    for {a, b} <- stretches, max(a, first) <= min(b, last), do: {max(a, first), min(b, last)}
  end

  # The first position from `low` on where `before?` is false for x, by bisection.
  defp position(_, low, high, _) when low == high, do: low

  defp position(series, low, high, before?) do
    middle = div(low + high, 2)

    if before?.(Series.x(series, middle)),
      do: position(series, middle + 1, high, before?),
      else: position(series, low, middle, before?)
  end

  @doc "Rows by the stretch that they are in, without the stretches that have none."
  def group([], _), do: []

  def group([row | _] = rows, [{_, last} | rest]) when row > last, do: group(rows, rest)

  def group(rows, [{_, last} | rest]) do
    {group, rows} = Enum.split_while(rows, &(&1 <= last))
    [group | group(rows, rest)]
  end

  @doc "The least target that is enough for all stretches without a bridge."
  def needed(stretches, minimum),
    do: stretches |> Enum.map(&need(rows(&1), minimum)) |> Enum.sum()

  def need(rows, minimum), do: min(rows, minimum)
  def rows({first, last}), do: last - first + 1
end
