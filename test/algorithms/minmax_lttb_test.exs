defmodule Downsampler.MinMaxLttbTest do
  use ExUnit.Case, async: true

  import Downsampler.Case
  import Downsampler.Data

  for backend <- backends() do
    describe "#{backend}" do
      @backend backend

      test "LTTB of the extremes" do
        assert indices(@backend, nil, saw(), 8, []) == [0, 12, 37, 64, 101, 133, 170, 199]

        assert indices(@backend, nil, saw(), 8, preselection_ratio: 2) ==
                 [0, 22, 37, 96, 101, 133, 170, 199]
      end

      test "plain LTTB when the ratio is not exceeded" do
        lttb = indices(@backend, nil, saw(), 8, algorithm: :lttb)
        assert indices(@backend, nil, saw(), 8, preselection_ratio: 25) == lttb
      end

      test "plain LTTB when preselection leaves too few rows" do
        # The inner rows are all in the first bucket, but one.
        x = Enum.to_list(0..997) ++ [10 ** 12, 10 ** 12 + 1]
        y = for i <- 0..999, do: rem(i * 7919, 1009)

        assert indices(@backend, x, y, 100, []) ==
                 indices(@backend, x, y, 100, algorithm: :lttb)

        assert length(indices(@backend, x, y, 100, bucket_by: :count)) == 100
      end

      test "a constant series" do
        rows = indices(@backend, nil, List.duplicate(1.0, 1000), 10, [])
        assert length(rows) == 10
        assert {hd(rows), List.last(rows)} == {0, 999}
      end

      test "two points" do
        assert indices(@backend, nil, saw(), 2, []) == [0, 199]
      end
    end
  end
end
