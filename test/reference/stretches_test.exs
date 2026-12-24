defmodule Downsampler.StretchesTest do
  use ExUnit.Case, async: true

  import Downsampler.Case
  import Downsampler.Data

  alias Downsampler.Reference.Stretches

  test "the budget goes to the largest remainders" do
    assert Stretches.share([{10, 2}, {5, 2}, {3, 2}], 9) == [4, 3, 2]
    assert Stretches.share([{6, 2}, {5, 2}], 7) == [4, 3]
    assert Stretches.share([{5, 2}, {5, 2}], 5) == [3, 2]
    assert Stretches.share([{1, 1}, {100, 2}], 3) == [1, 2]
  end

  for backend <- backends() do
    describe "#{backend}" do
      @backend backend
      @nth [algorithm: :every_nth]

      test "every_nth of one stretch" do
        assert segments(@backend, nil, w(), 5, @nth) == [[0, 2, 4, 7, 9]]
        assert segments(@backend, nil, w(), 8, @nth) == [[0, 1, 3, 4, 6, 7, 9, 10]]
        assert segments(@backend, nil, w(), 1, @nth) == [[0]]
      end

      test "a missing row separates two stretches" do
        y = List.replace_at(w(), 5, nil)
        assert segments(@backend, nil, y, 6, @nth) == [[0, 1, 3], [6, 8, 10]]
        assert segments(@backend, irregular(), y, 6, @nth) == [[0, 1, 3], [6, 8, 10]]
      end

      test "offsets start at zero and end at the number of rows" do
        y = List.replace_at(w(), 5, nil)
        packed = Downsampler.Input.pack!(y)
        {config, _} = Downsampler.Options.build!(6, :index, @nth)
        {:ok, {_, offsets}} = raw(@backend, <<>>, packed.y, packed.validity, 6, config)
        assert offsets == <<0::little-64, 3::little-64, 6::little-64>>
      end

      test "missing rows at the ends only trim" do
        assert segments(@backend, nil, [nil, 1, 2, 3, nil, nil], 2, @nth) == [[1, 2]]
        assert segments(@backend, nil, [nil, 1, 2, 3, nil, nil], 9, @nth) == [[1, 2, 3]]
      end

      test "nothing to select" do
        for y <- [[], [nil], [nil, nil, nil]] do
          packed = Downsampler.Input.pack!(y)
          {config, _} = Downsampler.Options.build!(6, :index, @nth)

          assert raw(@backend, <<>>, packed.y, packed.validity, 6, config) ==
                   {:ok, {<<>>, <<0::64>>}}
        end
      end

      test "max_gap splits at larger jumps only" do
        x = [0, 1, 11, 12]
        y = [1, 2, 3, 4]
        assert segments(@backend, x, y, 9, [max_gap: 10] ++ @nth) == [[0, 1, 2, 3]]
        assert segments(@backend, x, y, 9, [max_gap: 9] ++ @nth) == [[0, 1], [2, 3]]
        x = [0.0, 1.0, 11.0, 12.0]
        assert segments(@backend, x, y, 9, [max_gap: 10] ++ @nth) == [[0, 1, 2, 3]]
        assert segments(@backend, x, y, 9, [max_gap: 9.5] ++ @nth) == [[0, 1], [2, 3]]
      end

      test "max_gap over the whole range of floats" do
        x = [-1.7e308, 1.7e308]
        assert segments(@backend, x, [1, 2], 9, [max_gap: 1.0] ++ @nth) == [[0], [1]]
      end

      test "a target of at least all present rows returns them, still split" do
        assert segments(@backend, nil, [1, 2, nil, 3], 3, @nth) == [[0, 1], [3]]
        assert segments(@backend, nil, [1, 2, nil, 3], 2 ** 80, @nth) == [[0, 1], [3]]
      end

      test "the shortest gaps are bridged" do
        # Gaps of 55, 18 and 19.
        opts = [max_gap: 10] ++ @nth
        assert segments(@backend, irregular(), w(), 4, opts) == [[0, 3], [6], [10]]
        assert segments(@backend, irregular(), w(), 3, opts) == [[0, 3], [6]]
        assert segments(@backend, irregular(), w(), 2, opts) == [[0], [6]]
        assert segments(@backend, irregular(), w(), 1, opts) == [[0]]
      end

      test "one gap stays, however small the target" do
        assert segments(@backend, nil, [1, 5, 2, nil, 7, 3, 9], 4, algorithm: :lttb) ==
                 [[0, 2], [4, 6]]
      end

      test "gaps in a small part leave at least half of the target to the rest" do
        # The last tenth has a gap at every other row, each of another length.
        rows = 20_000
        x = Enum.scan(0..(rows - 1), 0, fn row, x -> x + 900 + rem(row * 7919, 211) end)

        y =
          for row <- 0..(rows - 1) do
            cond do
              row < 18_000 and rem(row, 900) == 450 -> 100.0
              row < 18_000 or rem(row, 2) == 0 -> rem(row * 7919, 101) / 101
              true -> nil
            end
          end

        for algorithm <- [:lttb, :minmax, :minmax_lttb, :m4], target <- [500, 1000, 1010] do
          selected = indices(@backend, x, y, target, algorithm: algorithm)
          assert length(selected) <= target
          assert Enum.count(selected, &(&1 < 18_000)) >= 0.4 * target
          assert Enum.count(selected, &(&1 < 18_000 and rem(&1, 900) == 450)) == 20
        end
      end

      test "gaps of equal length are bridged together" do
        assert segments(@backend, nil, [1, nil, 2, nil, 3], 2, @nth) == [[0, 2]]
        y = [1, nil, 2, nil, 3, nil, nil, 4]
        assert segments(@backend, nil, y, 3, @nth) == [[0, 2], [7]]
      end

      test "a bridged stretch never selects its missing rows" do
        y = [1, 2, nil, 3, 4, nil, nil, nil, 5, 6]
        assert segments(@backend, nil, y, 5, @nth) == [[0, 1], [3, 4], [8]]
        assert segments(@backend, nil, y, 2, @nth) == [[0], [8]]
        assert segments(@backend, nil, y, 1, @nth) == [[0]]
        rows = segments(@backend, nil, List.duplicate([1, nil], 50) |> Enum.concat(), 7, @nth)
        assert rows |> Enum.concat() |> Enum.all?(&(rem(&1, 2) == 0))
      end

      test "more gaps than points: every other row is missing" do
        y = for i <- 0..999, do: if(rem(i, 2) == 0, do: i)
        rows = indices(@backend, nil, y, 10, @nth)
        assert length(rows) in 1..10
        assert Enum.all?(rows, &(rem(&1, 2) == 0))
        assert List.last(rows) > 500
      end

      test "many gaps take little time" do
        y = for i <- 0..99_999, do: if(rem(i, 2) == 0, do: i)
        {time, rows} = :timer.tc(fn -> indices(@backend, nil, y, 100, @nth) end)
        assert length(rows) <= 100
        assert time < 2_000_000
      end
    end
  end
end
