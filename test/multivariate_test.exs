defmodule Downsampler.MultivariateTest do
  use ExUnit.Case, async: true

  import Downsampler, only: [multivariate_indices: 3, multivariate_indices: 4]
  import Downsampler.Case, only: [backends: 0]

  alias Downsampler.Binary

  @nan <<0, 0, 0, 0, 0, 0, 0xF8, 0x7F>>
  defp i64(xs), do: for(x <- xs, into: <<>>, do: <<x::little-signed-64>>)
  defp f64(xs), do: for(x <- xs, into: <<>>, do: <<x::float-little-64>>)

  # A flat column of 40 rows with other values at some of them.
  defp flat(value, others), do: for(i <- 0..39, do: Map.get(others, i, value))
  defp xs, do: Enum.to_list(0..39)

  for backend <- backends() do
    describe "#{backend}" do
      @opts [backend: backend]

      test "spikes of different columns, and of all at once" do
        cpu = flat(10, %{7 => 95})
        memory = flat(4000, %{22 => 9000})
        assert Enum.all?([7, 22], &(&1 in multivariate_indices(xs(), [cpu, memory], 8, @opts)))
        both = [flat(1, %{15 => 9}), flat(5, %{15 => 1}), flat(0, %{15 => 1})]

        for score <- [:max, :sum],
            do: assert(15 in multivariate_indices(xs(), both, 5, [score: score] ++ @opts))
      end

      test "normalization keeps large numbers from winning" do
        # One bucket: a full swing in percent against a tenth of one in bytes.
        percent = flat(0.0, %{10 => 100.0})
        bytes = flat(1.0e12, %{20 => 1.1e12, 0 => 0.0})
        columns = [percent, bytes]
        assert multivariate_indices(xs(), columns, 3, @opts) == [0, 10, 39]
        assert multivariate_indices(xs(), columns, 3, [normalize: :none] ++ @opts) != [0, 10, 39]
      end

      test "weights move the choice, and 0 takes a column out" do
        a = flat(0, %{10 => 100})
        b = flat(0, %{25 => 100})
        pick = fn opts -> multivariate_indices(xs(), [a, b], 3, opts ++ @opts) end
        assert pick.(weights: [1, 0.01]) == [0, 10, 39]
        assert pick.(weights: [0.01, 1]) == [0, 25, 39]
        assert pick.(weights: [5, 0]) == Downsampler.lttb(a, 3) |> Enum.map(&elem(&1, 0))
        assert pick.(weights: [0, 5]) == Downsampler.lttb(b, 3) |> Enum.map(&elem(&1, 0))
        # Only proportions count.
        assert pick.(weights: [1.0e-300, 2.0e-300]) == pick.(weights: [1.0e300, 2.0e300])
      end

      test "sum prefers a change in all columns, max the largest one" do
        a = flat(0, %{10 => 100, 20 => 70})
        b = flat(0, %{30 => 100, 20 => 70})
        assert multivariate_indices(xs(), [a, b], 3, [score: :sum] ++ @opts) == [0, 20, 39]
        assert 20 not in multivariate_indices(xs(), [a, b], 3, [score: :max] ++ @opts)
      end

      test "constant columns have no say, and only constant ones give the first of each bucket" do
        a = Enum.map(xs(), &rem(&1 * 7, 13))
        expected = Downsampler.indices(xs(), a, 9, algorithm: :lttb)

        for c <- [0, 0.1, -3],
            do: assert(multivariate_indices(xs(), [flat(c, %{}), a], 9, @opts) == expected)

        assert multivariate_indices(xs(), [flat(0.1, %{}), flat(7, %{})], 4, @opts) == [
                 0,
                 1,
                 20,
                 39
               ]
      end

      test "one column is LTTB, also a constant one" do
        for y <- [flat(0.1, %{}), Enum.map(xs(), &rem(&1 * 7, 13)), flat(-1, %{3 => nil, 9 => 4})] do
          assert multivariate_indices(xs(), [y], 9, @opts) ==
                   Downsampler.indices(xs(), y, 9, algorithm: :lttb)
        end
      end

      test "negative values and extreme ones" do
        a = flat(-5, %{12 => -90})

        for scale <- [1, 1.0e306, 1.0e-300, 5.0e-324 * 2 ** 10] do
          b = Enum.map(flat(-1, %{28 => 1}), &(&1 * scale * 1.0))
          rows = multivariate_indices(xs(), [a, b], 8, @opts)
          assert 12 in rows and 28 in rows

          assert length(
                   multivariate_indices(xs(), [a, b], 8, [normalize: :none, score: :sum] ++ @opts)
                 ) == 8
        end
      end

      test "x is used exactly, also at uneven steps" do
        base = 2 ** 62
        steps = [0, 1, 2, 3, 50, 51, 52, 53, 100, 101]
        a = [1, 5, 2, 8, 1, 9, 3, 3, 7, 2]
        b = [4, 4, 9, 1, 2, 2, 8, 1, 1, 6]
        small = multivariate_indices(steps, [a, b], 5, @opts)
        assert multivariate_indices(Enum.map(steps, &(&1 + base)), [a, b], 5, @opts) == small
        assert multivariate_indices(Enum.map(steps, &(&1 / 1)), [a, b], 5, @opts) == small

        assert Enum.any?(
                 4..9,
                 &(multivariate_indices(Enum.to_list(0..9), [a, b], &1) !=
                     multivariate_indices(steps, [a, b], &1, @opts))
               )
      end

      test "a row that is missing in one column is a gap for all" do
        a = flat(1, %{5 => nil, 8 => 3})
        b = flat(1, %{20 => nil, 21 => nil, 30 => 4})
        opts = [gap_policy: :strict] ++ @opts
        segments = Downsampler.multivariate_segments(xs(), [a, b], 12, opts)
        assert Enum.map(segments, &{hd(&1), List.last(&1)}) == [{0, 4}, {6, 19}, {22, 39}]

        assert_raise ArgumentError, ~r/preserve 3 segments.*target is 6$/, fn ->
          multivariate_indices(xs(), [a, b], 5, opts)
        end
      end

      test "normalization is for each stretch" do
        # The second stretch has a huge value. It must not change what the first one selects.
        a = for i <- 0..19, do: rem(i * 7, 5)
        b = for i <- 0..19, do: rem(i * 3, 11)
        xs = Enum.concat(0..19, 1000..1019)
        opts = [max_gap: 1, gap_policy: :strict] ++ @opts

        [first, _] =
          Downsampler.multivariate_segments(
            xs,
            [a ++ a, b ++ Enum.map(b, &(&1 * 1.0e9))],
            16,
            opts
          )

        assert first == multivariate_indices(Enum.to_list(0..19), [a, b], 8, @opts)
      end

      test "packed: the values at the indices, and as many columns as you like" do
        columns = for c <- 1..40, do: f64(for i <- 0..39, do: rem(i * c, 17) / 7)
        x = i64(Enum.map(xs(), &(&1 * 5)))

        validity = [
          :binary.copy(<<1>>, 20) <> <<0>> <> :binary.copy(<<9>>, 19) | List.duplicate(nil, 39)
        ]

        opts = [validity: validity] ++ @opts

        for columns <- [columns, Enum.take(columns, 32), Enum.take(columns, 33)] do
          opts = Keyword.update!(opts, :validity, &Enum.take(&1, length(columns)))
          {indices, offsets} = Binary.multivariate_segments(x, columns, 12, opts)
          assert Binary.multivariate_indices(x, columns, 12, opts) == indices
          assert Binary.to_list(offsets) |> length() == 3

          assert Binary.multivariate_downsample(x, columns, 12, opts) ==
                   {Binary.gather(x, indices, type: :i64),
                    Enum.map(columns, &Binary.gather(&1, indices)), offsets}
        end
      end

      test "no rows" do
        assert multivariate_indices([], [[], []], 5, @opts) == []
        assert Downsampler.multivariate_segments([], [[]], 5, [max_gap: 0.5] ++ @opts) == []

        assert Binary.multivariate_downsample(<<>>, [<<>>, <<>>], 5, @opts) ==
                 {<<>>, [<<>>, <<>>], <<0::64>>}

        assert multivariate_indices([1, 2], [[nil, 1], [1, nil]], 5, @opts) == []
      end

      test "bad data names the column and the row" do
        x = i64([1, 2, 3])
        good = f64([1, 2, 3])
        bad = f64([1, 2]) <> @nan

        assert_raise ArgumentError, ~r/column 1 is NaN or infinite at row 2/, fn ->
          Binary.multivariate_indices(x, [good, bad, bad], 2, @opts)
        end

        assert Binary.multivariate_indices(
                 x,
                 [good, bad],
                 5,
                 [validity: [nil, <<1, 1, 0>>]] ++ @opts
               ) == i64([0, 1])

        assert_raise ArgumentError, ~r/x must not decrease, but it does at row 1/, fn ->
          Binary.multivariate_indices(i64([2, 1, 3]), [bad], 2, @opts)
        end
      end
    end
  end

  test "refuses what does not fit" do
    a = [1, 2, 3]
    x = i64(a)

    for {call, message} <- [
          {fn -> multivariate_indices(a, [], 2) end, ~r/at least one column/},
          {fn -> apply(Downsampler, :multivariate_indices, [a, :a, 2]) end, ~r/list of columns/},
          {fn -> multivariate_indices(a, [a, [1]], 2) end,
           ~r/x and column 1 must have the same length, got: 3 and 1/},
          {fn -> multivariate_indices(a, [a, [1, :b, 3]], 2) end,
           ~r/column 1: y at row 1 is not a number: :b/},
          {fn -> multivariate_indices(a, [a], 1) end, ~r/target of at least 2/},
          {fn -> multivariate_indices(a, [a], 2, algorithm: :m4) end, ~r/no :algorithm/},
          {fn -> multivariate_indices(a, [a], 2, normalize: true) end,
           ~r/:normalize must be one of/},
          {fn -> multivariate_indices(a, [a], 2, score: :mean) end, ~r/:score must be one of/},
          {fn -> multivariate_indices(a, [a], 2, weights: [1, 2]) end, ~r/for each of 1 columns/},
          {fn -> multivariate_indices(a, [a], 2, weights: 1) end, ~r/:weights/},
          {fn -> multivariate_indices(a, [a], 2, weights: [-1]) end, ~r/finite number from 0/},
          {fn -> multivariate_indices(a, [a], 2, weights: [10 ** 400]) end,
           ~r/finite number from 0/},
          {fn -> multivariate_indices(a, [a, a], 2, weights: [0, 0.0]) end, ~r/not 0/},
          {fn -> multivariate_indices(a, [a], 2, foo: 1) end, ~r/unknown option :foo/},
          {fn -> Binary.multivariate_indices(x, [], 2) end, ~r/at least one column/},
          {fn -> Binary.multivariate_indices(x, [x, <<1>>], 2) end,
           ~r/column 1 must be a multiple of 8/},
          {fn -> Binary.multivariate_indices(x, [x, <<0::64>>], 2) end,
           ~r/x and column 1 must have the same length/},
          {fn -> Binary.multivariate_indices(x, [x], 2, validity: <<1, 1, 1>>) end,
           ~r/:validity must be a list/},
          {fn -> Binary.multivariate_indices(x, [x], 2, validity: [nil, nil]) end,
           ~r/for each of 1 columns/},
          {fn -> Binary.multivariate_indices(x, [x], 2, validity: [<<1>>]) end,
           ~r/one byte for each of 3 rows/},
          {fn -> Binary.multivariate_indices(x, [x], 2, x_type: :index) end, ~r/:x_type/}
        ] do
      assert_raise ArgumentError, message, call
    end
  end
end

defmodule Downsampler.MultivariatePropertiesTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Downsampler.{Binary, Data}

  defp opts(call, more \\ []),
    do: Keyword.merge([x_type: call.x_type, validity: call.validity] ++ call.opts, more)

  defp indices(call, more \\ []) do
    call.x
    |> Binary.multivariate_indices(
      call.columns,
      call.target,
      opts(call, [gap_policy: :adaptive] ++ more)
    )
    |> Binary.to_list()
  end

  @tag timeout: 60_000
  property "rows are valid, in order, and as many as the target" do
    check all call <- Data.many(), max_runs: Data.runs(500) do
      rows = indices(call)

      present =
        for row <- 0..(call.rows - 1)//1,
            Enum.all?(call.validity, &(&1 == nil or :binary.at(&1, row) != 0)),
            do: row

      assert rows == rows |> Enum.sort() |> Enum.uniq()
      assert rows -- present == []
      assert length(rows) == min(call.target, length(present))
      assert indices(call) == rows

      if present != [],
        do: assert({hd(rows), List.last(rows)} == {hd(present), List.last(present)})
    end
  end

  property "one column selects what LTTB does" do
    check all call <- Data.many(constant(1)), max_runs: Data.runs(500) do
      lttb = Keyword.take(opts(call), [:x_type, :max_gap]) ++ [algorithm: :lttb]
      lttb = if hd(call.validity), do: [validity: hd(call.validity)] ++ lttb, else: lttb

      assert indices(call) ==
               call.x |> Binary.indices(hd(call.columns), call.target, lttb) |> Binary.to_list()
    end
  end

  property "the order of the columns does not matter for :max" do
    check all call <- Data.many(), seed <- integer(), max_runs: Data.runs(500) do
      weights = call.opts[:weights] || List.duplicate(1, length(call.columns))
      :rand.seed(:exsss, seed)

      {columns, validity, weights} =
        [call.columns, call.validity, weights] |> Enum.zip() |> Enum.shuffle() |> unzip()

      other = %{call | columns: columns, validity: validity}
      assert indices(call, score: :max) == indices(other, score: :max, weights: weights)
    end
  end

  property "the unit of a column does not matter" do
    # Powers of two are exact, so nothing is rounded in another way.
    check all rows <- integer(5..80),
              columns <-
                list_of(list_of(integer(-1000..1000), length: rows), min_length: 2, max_length: 4),
              scales <- list_of(integer(-300..300), length: length(columns)),
              target <- integer(3..20),
              score <- member_of([:max, :sum]) do
      xs = Enum.to_list(1..rows)

      scaled =
        for {ys, scale} <- Enum.zip(columns, scales), do: Enum.map(ys, &(&1 * 2.0 ** scale))

      assert Downsampler.multivariate_indices(xs, columns, target, score: score) ==
               Downsampler.multivariate_indices(xs, scaled, target, score: score)
    end
  end

  test "neither does its zero, apart from ties" do
    xs = Enum.to_list(0..299)
    a = for i <- xs, do: :math.sin(i / 9) * 40 + rem(i * 7919, 101) / 10
    b = for i <- xs, do: :math.cos(i / 31) * 7 + rem(i * 104_729, 89) / 50
    moved = [Enum.map(a, &(&1 * 3.7 + 1000)), Enum.map(b, &(&1 * 0.013 - 55))]

    for score <- [:max, :sum], target <- [10, 50, 100] do
      assert Downsampler.multivariate_indices(xs, [a, b], target, score: score) ==
               Downsampler.multivariate_indices(xs, moved, target, score: score)
    end
  end

  if Downsampler.native_available?() do
    defp run(call, more) do
      {:ok, Binary.multivariate_downsample(call.x, call.columns, call.target, opts(call, more))}
    rescue
      error in ArgumentError -> {:error, error.message}
    end

    @tag timeout: 60_000
    property "both backends return the same bits" do
      check all call <- Data.many(), max_runs: Data.runs(2_000) do
        blood = run(call, backend: :blood)
        assert blood == run(call, backend: :elixir)

        with {:error, message} <- blood do
          assert call.opts[:gap_policy] == :strict and message =~ "insufficient"
        end
      end
    end
  end

  defp unzip(rows) do
    {for({column, _, _} <- rows, do: column), for({_, mask, _} <- rows, do: mask),
     for({_, _, weight} <- rows, do: weight)}
  end
end
