defmodule Downsampler.M4Test do
  use ExUnit.Case, async: true

  import Downsampler.Case
  import Downsampler.Data

  for backend <- backends() do
    describe "#{backend}" do
      @backend backend
      @m4 [algorithm: :m4]

      test "first, extremes and last of each bucket" do
        assert indices(@backend, nil, w(), 4, @m4) == [0, 3, 11]
        assert indices(@backend, nil, w(), 7, @m4) == [0, 3, 11]
        assert indices(@backend, nil, w(), 8, @m4) == [0, 3, 5, 6, 7, 9, 11]
      end

      test "buckets of equal width or of equal count" do
        x = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 100]
        assert indices(@backend, x, w(), 8, @m4) == [0, 3, 10, 11]
        opts = [bucket_by: :count] ++ @m4
        assert indices(@backend, x, w(), 8, opts) == [0, 3, 5, 6, 7, 9, 11]
      end

      test "equal values" do
        assert indices(@backend, nil, List.duplicate(1.0, 12), 8, @m4) == [0, 5, 6, 11]
      end

      test "x_range" do
        assert indices(@backend, nil, w(), 4, [x_range: {1, 10}] ++ @m4) == [1, 3, 7, 10]
      end

      test "small stretches keep all their rows" do
        y = [1, 1, 1, nil, 5, 4, 3, 2, 1, 2, 3]
        assert segments(@backend, nil, y, 7, @m4) == [[0, 1, 2], [4, 8, 10]]
      end
    end
  end
end
