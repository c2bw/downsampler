defmodule Downsampler.StreamTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Downsampler.Data, only: [w: 0, irregular: 0]

  defp stream(data, size, opts \\ []),
    do: data |> Downsampler.stream(size, opts) |> Enum.to_list()

  property "rows that fill all buckets give what lttb gives" do
    y =
      one_of([
        map(integer(-3..3), &(&1 / 1)),
        integer(-1000..1000),
        map(integer(-(2 ** 53)..(2 ** 53)), &(&1 / 2 ** 53 * 1.7e308))
      ])

    check all size <- integer(1..12),
              buckets <- integer(0..20),
              rows = size * buckets + 2,
              ys <- list_of(y, length: rows),
              steps <- list_of(integer(0..9), length: rows),
              start <- member_of([0, 1_700_000_000_000_000_000, -(2 ** 63)]),
              divide <- member_of([nil, 7, 1.0e-285]),
              max_runs: 1000 do
      xs = Enum.scan(steps, start, &+/2)
      xs = if divide, do: Enum.map(xs, &(&1 / divide)), else: xs
      points = Enum.zip(xs, ys)
      target = buckets + 2
      assert stream(points, size) == Downsampler.lttb(points, target, backend: :elixir)
      assert stream(ys, size) == Downsampler.lttb(ys, target, backend: :elixir)
    end
  end

  property "any size and gaps: rows of the input, with both ends of each stretch" do
    check all rows <- list_of({integer(0..9), one_of([integer(-9..9), integer(-9..9), nil])}),
              size <- one_of([integer(1..9), map(integer(100..900), &(&1 / 100))]),
              max_gap <- member_of([nil, 7]) do
      {rows, _} = Enum.map_reduce(rows, 0, fn {step, y}, x -> {{x + step, y}, x + step} end)
      rows = rows |> Enum.with_index() |> Enum.map(fn {{x, y}, id} -> %{x: x, y: y, id: id} end)
      selected = stream(rows, size, max_gap: max_gap)
      ids = Enum.map(selected, & &1.id)
      assert ids == Enum.sort(Enum.uniq(ids))
      assert selected -- rows == []

      # All present rows, as the target is no limit here.
      stretches = Downsampler.segments(rows, length(rows) + 4, max_gap: max_gap)

      for stretch <- stretches do
        inside = Enum.filter(ids, &(&1 in stretch))
        assert hd(inside) == hd(stretch)
        assert List.last(inside) == List.last(stretch)
        inner = length(stretch) - 2
        if inner >= 0, do: assert_in_delta(length(inside), inner / size + 2, 1)
      end

      assert Enum.all?(ids, &(&1 in Enum.concat(stretches)))
    end
  end

  test "all shapes, and the original terms" do
    points = Enum.zip(irregular(), w())
    # Ten rows between the ends, so buckets of 5 are a target of 4.
    expected = Downsampler.lttb(points, 4)
    assert stream(points, 5) == expected

    assert stream(Enum.map(points, fn {x, y} -> %{x: x, y: y} end), 5) ==
             Enum.map(expected, fn {x, y} -> %{x: x, y: y} end)

    rows = Enum.map(points, fn {x, y} -> [y, x] end)

    assert stream(rows, 5, x: &List.last/1, y: &hd/1) ==
             Enum.map(expected, fn {x, y} -> [y, x] end)

    assert stream(rows, 5, y: &hd/1) ==
             Enum.map(Downsampler.lttb(w(), 4), fn {i, _} -> Enum.at(rows, i) end)
  end

  test "few rows" do
    assert stream([], 3) == []
    assert stream([7], 3) == [{0, 7}]
    assert stream([7, 8], 3) == [{0, 7}, {1, 8}]
    assert stream([7, 8, 9], 3) == [{0, 7}, {1, 8}, {2, 9}]
    assert stream([nil, nil], 3) == []
    assert stream([nil, 7, nil, 8], 3) == [{1, 7}, {3, 8}]
  end

  test "endless streams take only the rows that are needed" do
    counter = :counters.new(1, [])

    rows =
      Stream.iterate(0, &(&1 + 1))
      |> Stream.map(fn i -> :counters.add(counter, 1, 1) && {i, rem(i * 7919, 101)} end)

    lazy = Downsampler.stream(rows, 10)
    assert :counters.get(counter, 1) == 0
    assert length(Enum.take(lazy, 6)) == 6
    # The first row, five buckets, the one after them, and the row that ends it.
    assert :counters.get(counter, 1) <= 1 + 6 * 10 + 1
    assert Enum.take(lazy, 6) == Enum.take(lazy, 6)
  end

  test "a fraction as size" do
    assert 1..102 |> Enum.map(&rem(&1 * 7919, 101)) |> stream(2.5) |> length() == 42
  end

  for {name, message, data, size, opts} <- [
        {"a size below 1", ~r/bucket size/, [1], 0.5, []},
        {"a size that is no number", ~r/bucket size/, [1], :a, []},
        {"a huge size", ~r/bucket size/, [1], 1.0e300, []},
        {"an unknown option", ~r/unknown option :backend/, [1], 2, [backend: :blood]},
        {"a wrong max_gap", ~r/:max_gap must be a positive number/, [1], 2, [max_gap: 0]},
        {"no function", ~r/:y must be a function/, [1], 2, [y: 1]},
        {"options that are no keywords", ~r/keyword/, [1], 2, [1]}
      ] do
    test "refuses #{name} before it runs" do
      assert_raise ArgumentError, unquote(Macro.escape(message)), fn ->
        Downsampler.stream(unquote(data), unquote(size), unquote(opts))
      end
    end
  end

  for {name, message, data} <- [
        {"unsorted x", ~r/x must not decrease, but it does at row 2/, [{1, 1}, {3, 1}, {2, 1}]},
        {"unsorted x at a missing row", ~r/decrease, but it does at row 1/, [{1, 1}, {0, nil}]},
        {"x that is no number", ~r/x at row 1 is not a number: nil/, [{1, 1}, {nil, 1}]},
        {"x beyond 64 bits", ~r/x at row 0 does not fit/, [{2 ** 63, 1}]},
        {"y that is no number", ~r/y at row 1 is not a number: :a/, [1, :a]},
        {"y beyond floats", ~r/y at row 0 is too large/, [10 ** 400]},
        {"another shape", ~r/expected a point \{x, y\} at row 1/, [{1, 1}, 2]}
      ] do
    test "refuses #{name}" do
      assert_raise ArgumentError, unquote(Macro.escape(message)), fn ->
        stream(unquote(Macro.escape(data)), 2)
      end
    end
  end
end
