defmodule Downsampler.PropertiesTest.Checks do
  # What the documentation promises, computed in the plainest way.
  import ExUnit.Assertions

  @doc "What one algorithm promises beyond the others."
  def promises(:every_nth, call, segments, present),
    do: exact(call, Enum.concat(segments), present)

  def promises(algorithm, call, segments, present) when algorithm in [:lttb, :minmax_lttb] do
    exact(call, Enum.concat(segments), present)
    endpoints(call, segments, present)
  end

  def promises(:minmax, call, segments, present), do: buckets(call, segments, present, 2)

  def promises(:m4, call, segments, present) do
    buckets(call, segments, present, 4)
    rows = Enum.concat(segments)

    if present != [],
      do: assert({hd(rows), List.last(rows)} == {hd(present), List.last(present)})
  end

  defp buckets(call, segments, present, size) do
    rows = Enum.concat(segments)
    extremes(call, rows, present)
    expected = by_definition(call, size)
    if expected, do: assert(rows == expected)
  end

  @doc "The rows that may be selected."
  def present(call) do
    for {x, row} <- Enum.with_index(call.xs),
        call.validity == <<>> or :binary.at(call.validity, row) != 0,
        inside?(x, call.config.x_range),
        do: row
  end

  defp inside?(_, nil), do: true
  defp inside?(x, {{_, from}, {_, to}}), do: x >= from and x <= to

  def exact(call, rows, present), do: assert(length(rows) == min(call.target, length(present)))

  @doc "Segments begin and end at gaps, and at the first and the last present row."
  def endpoints(call, segments, present) do
    xs = List.to_tuple(call.xs)
    allowed = MapSet.new(present)

    gap? = fn from, to ->
      from not in allowed or to not in allowed or
        case call.config.max_gap do
          nil -> false
          {:i64, gap} -> elem(xs, to) - elem(xs, from) > gap
          {:f64, gap} -> elem(xs, to) * 0.5 - elem(xs, from) * 0.5 > gap * 0.5
        end
    end

    for segment <- segments do
      first = hd(segment)
      last = List.last(segment)
      assert gap?.(first - 1, first)
      assert gap?.(last, last + 1)
    end

    if present != [] do
      assert segments |> hd() |> hd() == hd(present)
      assert segments |> List.last() |> List.last() == List.last(present)
    end
  end

  @doc "The least and the greatest y are selected."
  def extremes(_, _, []), do: :ok

  def extremes(call, rows, present) do
    ys = List.to_tuple(call.ys)
    selected = Enum.map(rows, &elem(ys, &1))
    all = Enum.map(present, &elem(ys, &1))
    assert Enum.min(selected) == Enum.min(all)
    assert Enum.max(selected) == Enum.max(all)
  end

  @doc """
  For one stretch with integer x, puts each row into its bucket by the definition, and selects from
  each bucket. Returns nil for other calls.
  """
  def by_definition(call, size) do
    rows = length(call.ys)
    gaps? = call.validity != <<>> or call.config.max_gap != nil

    if gaps? or call.config.x_type == :f64 or call.config.x_range != nil or call.target >= rows do
      nil
    else
      k = div(call.target, size)
      ys = List.to_tuple(call.ys)

      # The first bucket i, from 1, whose limit is not below: at / width <= i / k.
      bucket = fn at, width ->
        if width == 0, do: 1, else: max(1, div(at * k + width - 1, width))
      end

      call.xs
      |> Enum.with_index()
      |> Enum.group_by(fn {x, row} ->
        if call.config.bucket_by == :count,
          do: by_count(row, rows, k),
          else: bucket.(x - hd(call.xs), List.last(call.xs) - hd(call.xs))
      end)
      |> Enum.sort()
      |> Enum.flat_map(fn {_, members} ->
        members = Enum.map(members, &elem(&1, 1))
        low = Enum.min_by(members, &elem(ys, &1))
        high = Enum.max_by(members, &elem(ys, &1))
        ends = if size == 4, do: [hd(members), List.last(members)], else: []
        Enum.uniq(Enum.sort([low, high | ends]))
      end)
    end
  end

  defp by_count(row, rows, k), do: Enum.find(1..k, &(row <= div(&1 * (rows - 1), k)))
end

for backend <- Downsampler.Case.backends(), algorithm <- Downsampler.Data.algorithms() do
  defmodule Module.concat([
              Downsampler.PropertiesTest,
              Macro.camelize("#{backend}"),
              Macro.camelize("#{algorithm}")
            ]) do
    use ExUnit.Case, async: true
    use ExUnitProperties

    import Downsampler.Case, only: [select: 6]
    import Downsampler.PropertiesTest.Checks

    @backend backend
    @algorithm algorithm

    @tag timeout: 60_000
    property "#{backend} #{algorithm} keeps its contract" do
      check all call <- Downsampler.Data.call(@algorithm), max_runs: 500 do
        copies = {:binary.copy(call.x), :binary.copy(call.y), :binary.copy(call.validity)}
        segments = run(call)
        rows = Enum.concat(segments)
        present = present(call)

        assert rows == rows |> Enum.sort() |> Enum.uniq()
        assert MapSet.subset?(MapSet.new(rows), MapSet.new(present))
        assert length(rows) <= call.target
        assert [] not in segments
        assert segments == run(call)
        assert copies == {call.x, call.y, call.validity}
        if call.target >= length(present), do: assert(rows == present)

        # Gaps take at most half of the target.
        if call.target < length(present) and call.config.x_range == nil do
          minimum = Downsampler.Options.minimum(@algorithm)
          assert length(segments) <= minimum + div(call.target, 2)
        end

        promises(@algorithm, call, segments, present)
      end
    end

    defp run(call),
      do: select(@backend, call.x, call.y, call.validity, call.target, call.config)
  end
end
