defmodule Downsampler.MinMaxTest do
  use ExUnit.Case, async: true

  import Downsampler.Case
  import Downsampler.Data

  for backend <- backends() do
    describe "#{backend}" do
      @backend backend
      @minmax [algorithm: :minmax]
      @count [algorithm: :minmax, bucket_by: :count]

      test "the extremes of each bucket in order" do
        assert indices(@backend, nil, w(), 4, @minmax) == [0, 3, 7, 9]
        assert indices(@backend, nil, w(), 6, @minmax) == [0, 3, 6, 7, 9, 10]
        assert indices(@backend, nil, w(), 8, @minmax) == [0, 1, 3, 4, 6, 7, 9, 10]
      end

      test "an odd target uses one point less" do
        assert indices(@backend, nil, w(), 5, @minmax) == [0, 3, 7, 9]
      end

      test "buckets of equal width or of equal count" do
        assert indices(@backend, irregular(), w(), 8, @minmax) == [0, 3, 6, 7, 9, 10]
        assert indices(@backend, irregular(), w(), 8, @count) == [0, 1, 3, 4, 6, 7, 9, 10]
      end

      test "float x like integer x" do
        x = Enum.map(irregular(), &(&1 / 1))
        assert indices(@backend, x, w(), 8, @minmax) == [0, 3, 6, 7, 9, 10]
      end

      test "negative and large x" do
        for base <- [-1_700_000_000_000_000_000, 1_700_000_000_000_000_000, -50] do
          x = Enum.map(irregular(), &(&1 + base))
          assert indices(@backend, x, w(), 8, @minmax) == [0, 3, 6, 7, 9, 10]
        end
      end

      test "x over the whole width of i64" do
        x = [0, 1, 2 ** 62, 2 ** 63 - 2, 2 ** 63 - 1]
        assert indices(@backend, x, [1, 2, 3, 4, 5], 4, @minmax) == [0, 1, 2, 4]
      end

      test "x over the whole range of floats" do
        x = [-1.7e308, -1.0, 1.0, 1.6e308, 1.7e308]
        assert indices(@backend, x, [1, 2, 3, 4, 5], 4, @minmax) == [0, 1, 2, 4]
      end

      test "equal values give the first row of a bucket once" do
        assert indices(@backend, nil, List.duplicate(1.0, 12), 6, @minmax) == [0, 4, 8]
        assert indices(@backend, nil, [0.0, -0.0, 0.0, -0.0], 2, @minmax) == [0]
      end

      test "the first of several extremes" do
        assert indices(@backend, nil, [5, 9, 1, 9, 1, 5], 2, @minmax) == [1, 2]
      end

      test "equal x are one bucket" do
        assert indices(@backend, List.duplicate(7, 12), w(), 8, @minmax) == [0, 3]
        assert indices(@backend, List.duplicate(7.5, 12), w(), 8, @minmax) == [0, 3]
      end

      test "x_range aligns the buckets and drops the rest" do
        assert indices(@backend, nil, w(), 4, [x_range: {2, 9}] ++ @minmax) == [2, 3, 7, 9]
        assert indices(@backend, nil, w(), 4, [x_range: {4, 6}] ++ @minmax) == [4, 5, 6]
        assert indices(@backend, nil, w(), 4, [x_range: {5, 5}] ++ @minmax) == [5]
        assert segments(@backend, nil, w(), 4, [x_range: {20, 30}] ++ @minmax) == []
        assert segments(@backend, nil, w(), 4, [x_range: {-9, -1}] ++ @minmax) == []
        # Two buckets, from -12 to 0 and from 0 to 12.
        assert indices(@backend, nil, w(), 4, [x_range: {-12, 12}] ++ @minmax) == [0, 3, 7]
      end

      test "x_range between rows and with floats" do
        x = Enum.map(irregular(), &(&1 / 1))
        opts = [x_range: {4.5, 90.5}] ++ @minmax
        assert indices(@backend, x, w(), 4, opts) == [5, 7, 9]
        opts = [x_range: {-1.7e308, 1.7e308}] ++ @minmax
        assert indices(@backend, x, w(), 4, opts) == [0, 3, 7]
      end

      test "with x_range gaps only group the rows" do
        y = List.replace_at(w(), 5, nil)
        opts = [x_range: {0, 11}] ++ @minmax
        assert segments(@backend, nil, y, 4, opts) == [[0, 3], [7, 9]]
        # The stretch of row 1 has no extreme, and is left out.
        y = [5, nil, 6, nil, 9, 1, 2, 3, 4, 5, 6, 7]
        assert segments(@backend, nil, y, 2, opts) == [[4, 5]]
      end

      test "a stretch that gets all its rows keeps equal values" do
        y = [1, nil, 1, nil, 1, nil, nil, nil, 1, nil, 1, nil, 1]
        assert segments(@backend, nil, y, 5, @minmax) == [[0, 2, 4], [8]]
      end

      test "gaps count for bridged stretches" do
        # The rows 0, 1, 3 and 4 are bridged. Two of them are chosen.
        y = [5, 1, nil, 9, 5, nil, nil, nil, 3, 4, 5]
        assert segments(@backend, nil, y, 5, @minmax) == [[1, 3], [8, 10]]
      end

      test "two points" do
        assert indices(@backend, nil, w(), 2, @minmax) == [0, 3]
      end
    end
  end
end
