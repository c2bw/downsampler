defmodule Downsampler.ShapesTest do
  # Rows of any shape, by functions, and maps with :x and :y.
  use ExUnit.Case, async: true

  import Downsampler.Case, only: [backends: 0]
  import Downsampler.Data, only: [w: 0, irregular: 0, algorithms: 0]

  @options [x: &__MODULE__.at/1, y: &__MODULE__.load/1]
  def at(row), do: row.meta.at
  def load(row), do: row.load

  defp rows, do: for({x, y} <- Enum.zip(irregular(), w()), do: %{meta: %{at: x}, load: y, id: x})

  for backend <- backends() do
    test "#{backend}: functions give the same rows as points, and the original terms" do
      points = Enum.zip(irregular(), w())

      for algorithm <- algorithms() do
        opts = [algorithm: algorithm, backend: unquote(backend), max_gap: 10]
        indices = Downsampler.indices(points, 6, opts)
        assert Downsampler.indices(rows(), 6, opts ++ @options) == indices

        assert Downsampler.segments(rows(), 6, opts ++ @options) ==
                 Downsampler.segments(points, 6, opts)

        expected = Enum.map(indices, &Enum.at(rows(), &1))
        assert Downsampler.downsample(rows(), 6, opts ++ @options) == expected
        opts = Keyword.delete(opts, :algorithm)
        assert apply(Downsampler, algorithm, [rows(), 6, opts ++ @options]) == expected
      end
    end
  end

  test "maps with :x and :y need no options" do
    maps = for {x, y} <- Enum.zip(irregular(), w()), do: %{x: x, y: y, other: :kept}
    indices = Downsampler.lttb(irregular(), w(), 5) |> elem(0)
    assert Downsampler.lttb(maps, 5) |> Enum.map(& &1.x) == indices
    assert Enum.all?(Downsampler.lttb(maps, 5), &(&1.other == :kept))

    assert Downsampler.segments([%{x: 1, y: 2}, %{x: 2, y: nil}, %{x: 2.5, y: 1}], 3) == [
             [0],
             [2]
           ]
  end

  test "without :x the place of a row counts" do
    rows = for {x, y} <- Enum.zip(irregular(), w()), do: %{x: x, y: y}
    assert Downsampler.indices(rows, 5, y: & &1.y) == Downsampler.indices(w(), 5)
    assert Downsampler.lttb(rows, 5, y: & &1.y) |> Enum.all?(&is_map/1)
    # The function may get plain values and tuples too.
    assert Downsampler.lttb([{:a, 1}, {:b, 9}, {:c, 2}], 2, y: &elem(&1, 1)) == [{:a, 1}, {:c, 2}]
  end

  test "nil functions are off, and no rows give no rows" do
    assert Downsampler.lttb([{1, 2}, {2, 3}], 2, x: nil, y: nil) == [{1, 2}, {2, 3}]
    assert Downsampler.lttb([], 5, @options) == []
    assert Downsampler.segments([], 5, @options ++ [max_gap: 0.5]) == []
  end

  for {name, message, data, opts} <- [
        {"x without y", ~r/:x needs :y/, [1, 2], quote(do: [x: & &1])},
        {"no function", ~r/:y must be a function/, [1, 2], [y: :load]},
        {"a function of two", ~r/:y must be a function/, [1, 2], quote(do: [y: &{&1, &2}])},
        {"x that is no number", ~r/x at row 1 is not a number: :b/, [{0, 1}, {:b, 1}],
         quote(do: [x: &elem(&1, 0), y: &elem(&1, 1)])},
        {"y that is no number", ~r/y at row 1 is not a number: :b/, [1, :b],
         quote(do: [y: & &1])},
        {"a map without y", ~r/expected a map with :x and :y at row 1/,
         Macro.escape([%{x: 1, y: 1}, %{x: 1}]), []},
        {"a map without x", ~r/expected a map with :x and :y at row 0/, Macro.escape([%{y: 1}]),
         []},
        {"a map with a wrong x", ~r/x at row 0 is not a number: "1"/,
         Macro.escape([%{x: "1", y: 1}]), []}
      ] do
    test "refuses #{name}" do
      assert_raise ArgumentError, unquote(Macro.escape(message)), fn ->
        Downsampler.lttb(unquote(data), 5, unquote(opts))
      end
    end
  end

  test "columns and binaries take no functions" do
    for call <- [
          fn -> Downsampler.lttb([1, 2], [1, 2], 2, y: & &1) end,
          fn -> Downsampler.segments([1, 2], [1, 2], 2, x: & &1) end,
          fn -> Downsampler.Binary.indices(<<0::64>>, 2, y: & &1) end
        ] do
      assert_raise ArgumentError, ~r/applies to a list of rows/, call
    end
  end
end
