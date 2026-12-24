defmodule Downsampler.LttbTest do
  use ExUnit.Case, async: true

  import Downsampler.Case
  import Downsampler.Data

  for backend <- backends() do
    describe "#{backend}" do
      @backend backend
      @lttb [algorithm: :lttb]

      test "the largest triangles" do
        assert indices(@backend, [1, 2, 3, 4, 5], [10.0, 15.0, 12.0, 90.0, 14.0], 3, @lttb) ==
                 [0, 3, 4]

        assert indices(@backend, nil, w(), 4, @lttb) == [0, 3, 7, 11]
        assert indices(@backend, nil, w(), 5, @lttb) == [0, 3, 4, 9, 11]
        assert indices(@backend, nil, w(), 6, @lttb) == [0, 1, 3, 7, 9, 11]
        assert indices(@backend, nil, saw(), 8, @lttb) == [0, 2, 37, 96, 101, 133, 170, 199]
      end

      test "two points are the endpoints" do
        assert indices(@backend, nil, w(), 2, @lttb) == [0, 11]
      end

      test "the first row wins among equal areas" do
        assert indices(@backend, Enum.to_list(0..9), Enum.to_list(0..9), 4, @lttb) == [0, 1, 5, 9]
        assert indices(@backend, nil, List.duplicate(1.0, 12), 5, @lttb) == [0, 1, 4, 7, 11]
      end

      test "equal x" do
        x = List.duplicate(3, 12)
        assert indices(@backend, x, w(), 5, @lttb) == [0, 1, 4, 7, 11]
      end

      test "large timestamps select the same rows" do
        expected = indices(@backend, irregular(), w(), 6, @lttb)
        assert expected == [0, 1, 3, 7, 9, 11]

        for base <- [1_700_000_000_000_000_000, -1_700_000_000_000_000_000] do
          x = Enum.map(irregular(), &(&1 + base))
          assert indices(@backend, x, w(), 6, @lttb) == expected
        end
      end

      test "stretches have their own endpoints" do
        y = List.replace_at(w(), 5, nil)
        assert segments(@backend, nil, y, 6, @lttb) == [[0, 3, 4], [6, 7, 11]]
      end

      test "bridges when there are too many gaps" do
        opts = [max_gap: 10] ++ @lttb
        assert segments(@backend, irregular(), w(), 6, opts) == [[0, 3, 5], [6, 7, 11]]
        assert segments(@backend, irregular(), w(), 4, opts) == [[0, 5], [6, 11]]
        assert segments(@backend, irregular(), w(), 2, opts) == [[0, 11]]
      end

      test "the largest floats of both signs" do
        y = for i <- 0..19, do: if(rem(i, 2) == 0, do: 1.7e308, else: -1.7e308)
        assert length(indices(@backend, nil, y, 6, @lttb)) == 6

        x = for i <- 0..19, do: (i - 9.5) * 1.78e307
        assert length(indices(@backend, x, y, 6, @lttb)) == 6
      end

      test "scaling does not change what is selected" do
        # The same shape, by a power of two above and below the threshold.
        expected = indices(@backend, nil, saw(), 20, @lttb)

        for power <- [300, 390, 396, 400, 500, 1000] do
          y = Enum.map(saw(), &(&1 * :math.pow(2.0, power)))
          assert indices(@backend, nil, y, 20, @lttb) == expected
        end
      end
    end
  end
end
