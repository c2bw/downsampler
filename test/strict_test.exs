defmodule Downsampler.StrictTest do
  use ExUnit.Case, async: true

  import Downsampler.Case, only: [backends: 0]

  alias Downsampler.Binary

  @points [{0, 10.0}, {5, 15.0}, {10, 12.0}, {500, 60.0}, {505, 65.0}, {510, 62.0}]

  # Ten stretches of three rows each.
  defp short, do: for(i <- 0..9, j <- 0..2, do: {i * 1000 + j, rem(i * 7 + j * 5, 11)})

  for backend <- backends() do
    describe "#{backend}" do
      @opts [gap_policy: :strict, backend: backend]

      test "keeps the segments apart" do
        opts = [max_gap: 15] ++ @opts
        assert Downsampler.segments(@points, 6, opts) == [[0, 1, 2], [3, 4, 5]]
        assert Downsampler.segments(@points, 4, opts) == [[0, 2], [3, 5]]
        assert Downsampler.downsample(@points, 6, opts) == @points
      end

      test "adaptive bridges what strict refuses" do
        opts = [max_gap: 15, algorithm: :lttb]
        assert length(Downsampler.segments(short(), 12, opts)) < 10

        assert_raise ArgumentError,
                     "target of 12 points is insufficient to preserve 10 segments in strict " <>
                       "mode; minimum required target is 20",
                     fn -> Downsampler.segments(short(), 12, opts ++ @opts) end

        assert short() |> Downsampler.segments(20, opts ++ @opts) |> Enum.map(&length/1) ==
                 List.duplicate(2, 10)

        assert short() |> Downsampler.segments(25, opts ++ @opts) |> Enum.map(&length/1) ==
                 List.duplicate(3, 5) ++ List.duplicate(2, 5)
      end

      test "the minimum of each algorithm, limited by the rows" do
        # Stretches of 1, 2, 3 and 6 rows.
        y = [1, nil, 2, 3, nil, nil, 4, 9, 5, nil, 6, 1, 7, 2, 8, 3]

        for {algorithm, needed} <- [every_nth: 4, lttb: 7, minmax: 7, minmax_lttb: 7, m4: 10] do
          opts = [algorithm: algorithm] ++ @opts
          assert Downsampler.minimum_target(y, opts) == needed
          assert length(Downsampler.segments(y, needed, opts)) == 4

          assert_raise ArgumentError,
                       ~r/preserve 4 segments.*required target is #{needed}$/,
                       fn ->
                         Downsampler.segments(y, needed - 1, opts)
                       end
        end
      end

      test "singletons, equal x and missing rows at the ends" do
        assert Downsampler.segments([nil, 1, nil, nil, 2, nil, 3, nil], 3, @opts) == [
                 [1],
                 [4],
                 [6]
               ]

        assert Downsampler.segments([nil, nil], 2, @opts) == []
        assert Downsampler.segments([], 2, @opts) == []
        points = [{1, 1}, {1, 2}, {1, 3}, {9, 4}, {9, 5}]
        assert Downsampler.segments(points, 5, [max_gap: 1] ++ @opts) == [[0, 1, 2], [3, 4]]
      end

      test "a jump of exactly max_gap is no gap" do
        points = [{0, 1}, {10, 2}, {21, 3}, {31, 4}]
        assert Downsampler.segments(points, 4, [max_gap: 10] ++ @opts) == [[0, 1], [2, 3]]
        assert Downsampler.segments(points, 4, [max_gap: 11] ++ @opts) == [[0, 1, 2, 3]]
      end

      test "without gaps both policies select the same" do
        y = Downsampler.Data.saw()

        for algorithm <- Downsampler.Data.algorithms() do
          opts = [algorithm: algorithm]
          assert Downsampler.segments(y, 20, opts ++ @opts) == Downsampler.segments(y, 20, opts)
        end
      end

      test "with x_range the gaps cut the buckets of the axis" do
        # Buckets end at 10, 20, 30 and 40. The gap from 12 to 18 costs one of them.
        points = for x <- Enum.concat([0..12, 18..40]), do: {x, rem(x * 7, 13)}
        opts = [algorithm: :minmax, x_range: {0, 40}, max_gap: 1] ++ @opts
        [first, second] = Downsampler.segments(points, 10, opts)
        assert Enum.all?(first, &(&1 <= 12)) and Enum.all?(second, &(&1 >= 13))
        assert length(first ++ second) <= 10

        assert_raise ArgumentError, ~r/target is 4/, fn ->
          Downsampler.segments(points, 3, opts)
        end
      end

      test "packed columns" do
        x = for {x, _} <- @points, into: <<>>, do: <<x::little-signed-64>>
        y = for {_, y} <- @points, into: <<>>, do: <<y::float-little-64>>
        opts = [max_gap: 15] ++ @opts
        assert Binary.minimum_target(x, y, opts) == 4
        assert {indices, offsets} = Binary.segments(x, y, 4, opts)
        assert Binary.to_list(indices) == [0, 2, 3, 5]
        assert Binary.to_list(offsets) == [0, 2, 4]
        assert_raise ArgumentError, ~r/target is 4/, fn -> Binary.indices(x, y, 3, opts) end
        assert Binary.minimum_target(y, [validity: <<1, 0, 1, 0, 1, 1>>] ++ @opts) == 4
      end
    end
  end

  test "minimum_target counts gaps, or is the minimum of the algorithm" do
    assert Downsampler.minimum_target(@points, max_gap: 15) == 4
    assert Downsampler.minimum_target(@points) == 2
    assert Downsampler.minimum_target([], algorithm: :m4) == 4
    {xs, ys} = Enum.unzip(@points)
    assert Downsampler.minimum_target(xs, ys, max_gap: 15) == 4

    assert Downsampler.minimum_target([%{at: 0, v: 1}, %{at: 99, v: 2}],
             x: & &1.at,
             y: & &1.v,
             max_gap: 9
           ) == 2

    assert_raise ArgumentError, ~r/:strict/, fn ->
      Downsampler.minimum_target(@points, gap_policy: :adaptive)
    end
  end

  test "an unknown policy is refused, also by streams" do
    assert_raise ArgumentError, ~r/:gap_policy must be one of :adaptive, :strict/, fn ->
      Downsampler.segments(@points, 6, gap_policy: :never)
    end

    assert_raise ArgumentError, ~r/:gap_policy/, fn ->
      Downsampler.stream(@points, 6, gap_policy: :strict)
    end
  end
end

for backend <- Downsampler.Case.backends(), algorithm <- Downsampler.Data.algorithms() do
  defmodule Module.concat([
              Downsampler.StrictPropertiesTest,
              Macro.camelize("#{backend}"),
              Macro.camelize("#{algorithm}")
            ]) do
    use ExUnit.Case, async: true
    use ExUnitProperties

    import Downsampler.Case, only: [select: 6]
    import Downsampler.PropertyChecks

    @backend backend
    @algorithm algorithm

    @tag timeout: 60_000
    property "#{backend} #{algorithm}: strict bridges and drops nothing" do
      check all call <- Downsampler.Data.call(@algorithm, [:strict]), max_runs: 500 do
        minimum = Downsampler.Options.minimum(@algorithm)
        stretches = stretches(call)
        needed = stretches |> Enum.map(&min(length(&1), minimum)) |> Enum.sum()
        run = &select(@backend, call.x, call.y, call.validity, &1, call.config)

        if needed > min(call.target, max(length(call.ys), 4)) do
          assert run.(call.target) == {:error, {:target_too_small, needed, length(stretches)}}
        end

        target = max(call.target, needed)
        segments = run.(target)
        assert length(segments) == length(stretches)

        for {segment, stretch} <- Enum.zip(segments, stretches) do
          assert length(segment) >=
                   if(@algorithm == :minmax, do: 1, else: min(length(stretch), 1))

          assert segment == segment |> Enum.sort() |> Enum.uniq()
          assert segment -- stretch == []

          if @algorithm in [:lttb, :minmax_lttb, :m4] do
            assert {hd(segment), List.last(segment)} == {hd(stretch), List.last(stretch)}
          end
        end

        rows = Enum.concat(segments)
        assert length(rows) <= target

        if @algorithm in [:every_nth, :lttb, :minmax_lttb],
          do: assert(length(rows) == min(target, length(Enum.concat(stretches))))
      end
    end
  end
end
