defmodule DownsamplerTest do
  use ExUnit.Case, async: true
  doctest Downsampler

  import Downsampler.Data

  @points [{1, 10.0}, {2, 15.0}, {3, 12.0}, {4, 90.0}, {5, 14.0}]

  describe "points" do
    test "each algorithm" do
      assert Downsampler.lttb(@points, 3) == [{1, 10.0}, {4, 90.0}, {5, 14.0}]
      assert Downsampler.minmax(@points, 3) == [{1, 10.0}, {4, 90.0}]
      assert Downsampler.minmax_lttb(@points, 3) == [{1, 10.0}, {4, 90.0}, {5, 14.0}]
      assert Downsampler.m4(@points, 4) == [{1, 10.0}, {4, 90.0}, {5, 14.0}]
      assert Downsampler.every_nth(@points, 3) == [{1, 10.0}, {2, 15.0}, {4, 90.0}]
    end

    test "m4 refuses a target that cannot hold a bucket" do
      assert_raise ArgumentError, ~r/m4 needs a target of at least 4/, fn ->
        Downsampler.m4(@points, 3)
      end
    end

    test "the original terms come back" do
      points = [{1, 10}, {2.5, 1.5}]
      assert Downsampler.lttb(points, 2) === points
    end

    test "nothing and little" do
      for fun <- [&Downsampler.lttb/2, &Downsampler.m4/2, &Downsampler.minmax_lttb/2] do
        assert fun.([], 4) == []
        assert fun.([{1, 2}], 4) == [{1, 2}]
        assert fun.([{1, 2}, {1, 2}], 4) == [{1, 2}, {1, 2}]
      end
    end
  end

  describe "values and columns" do
    test "values come with their index" do
      assert Downsampler.lttb(w(), 4) == [{0, 0.0}, {3, 9.0}, {7, 0.0}, {11, 4.0}]
    end

    test "columns come as columns" do
      assert Downsampler.lttb(irregular(), w(), 4) == {[0, 3, 61, 100], [0.0, 9.0, 0.0, 4.0]}
      assert Downsampler.lttb([], [], 4) == {[], []}

      assert Downsampler.minmax(irregular(), w(), 8, bucket_by: :count) |> elem(1) ==
               [0.0, 5.0, 9.0, 2.0, 7.0, 0.0, 8.0, 1.0]
    end
  end

  describe "indices and segments" do
    test "indices of any algorithm" do
      assert Downsampler.indices(w(), 4, algorithm: :lttb) == [0, 3, 7, 11]
      assert Downsampler.indices(irregular(), w(), 4, algorithm: :m4) == [0, 3, 11]

      assert Downsampler.indices(irregular(), w(), 4) ==
               Downsampler.indices(irregular(), w(), 4, algorithm: :minmax_lttb)
    end

    test "segments flatten to indices" do
      y = List.replace_at(w(), 5, nil)
      assert Downsampler.segments(y, 6, algorithm: :lttb) == [[0, 3, 4], [6, 7, 11]]
      assert Downsampler.indices(y, 6, algorithm: :lttb) == [0, 3, 4, 6, 7, 11]
      assert Downsampler.segments([], 6) == []

      assert Downsampler.segments(irregular(), w(), 6, algorithm: :lttb, max_gap: 10) == [
               [0, 3, 5],
               [6, 7, 11]
             ]
    end

    test "downsample takes the algorithm as an option" do
      assert Downsampler.downsample(@points, 3, algorithm: :every_nth) ==
               Downsampler.every_nth(@points, 3)

      assert Downsampler.downsample(@points, 3) == Downsampler.minmax_lttb(@points, 3)
      assert Downsampler.downsample([1, 2], [3, 4], 2) == {[1, 2], [3, 4]}
      assert Downsampler.downsample([1, 2], [3, 4], 2, algorithm: :lttb) == {[1, 2], [3, 4]}
    end
  end

  describe "options" do
    test "reach the algorithm" do
      assert Downsampler.minmax(w(), 4, x_range: {2, 9}) == [
               {2, 1.0},
               {3, 9.0},
               {7, 0.0},
               {9, 8.0}
             ]

      assert length(Downsampler.minmax_lttb(saw(), 8, preselection_ratio: 2)) == 8
    end

    test "an algorithm function has its algorithm already" do
      assert_raise ArgumentError, ~r/algorithm/, fn ->
        Downsampler.lttb(w(), 4, algorithm: :m4)
      end
    end

    test "the backend can be chosen" do
      assert Downsampler.lttb(w(), 4, backend: :elixir) == Downsampler.lttb(w(), 4)

      if Downsampler.native_available?() do
        assert Downsampler.lttb(w(), 4, backend: :blood) == Downsampler.lttb(w(), 4)
      else
        assert_raise ArgumentError, ~r/native_backend/, fn ->
          Downsampler.lttb(w(), 4, backend: :blood)
        end
      end
    end
  end

  describe "bad data" do
    test "names the row" do
      assert_raise ArgumentError, ~r/x.*decrease.*row 2/, fn ->
        Downsampler.lttb([{1, 1}, {3, 1}, {2, 1}], 2)
      end

      assert_raise ArgumentError, ~r/too far apart/, fn ->
        Downsampler.lttb([{-(2 ** 63), 1}, {2 ** 63 - 1, 1}], 2)
      end
    end

    test "wrong arguments" do
      for call <- [
            fn -> Downsampler.lttb(:a, 3) end,
            fn -> Downsampler.lttb(<<1>>, 3) end,
            fn -> Downsampler.lttb([1], :a) end,
            fn -> Downsampler.lttb([1], 3, :a) end,
            fn -> Downsampler.lttb([1], [2], :a) end,
            fn -> Downsampler.lttb([1], 2, 3, []) end,
            fn -> Downsampler.lttb([1], [2], 3, :a) end,
            fn -> Downsampler.lttb([1 | 2], 3) end
          ] do
        assert_raise ArgumentError, call
      end
    end
  end
end
