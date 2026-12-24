defmodule Downsampler.BinaryTest do
  use ExUnit.Case, async: true
  doctest Downsampler.Binary

  import Downsampler.Data

  alias Downsampler.Binary

  defp i64(xs), do: for(x <- xs, into: <<>>, do: <<x::little-signed-64>>)
  defp f64(xs), do: for(x <- xs, into: <<>>, do: <<x::float-little-64>>)

  test "the same rows as with lists" do
    for algorithm <- [:lttb, :minmax, :minmax_lttb, :m4, :every_nth], n <- [4, 6, 8, 12] do
      expected = Downsampler.indices(irregular(), w(), n, algorithm: algorithm)
      opts = [algorithm: algorithm]
      assert Binary.to_list(Binary.indices(i64(irregular()), f64(w()), n, opts)) == expected

      assert Binary.to_list(
               Binary.indices(f64(irregular()), f64(w()), n, [x_type: :f64, y_type: :f64] ++ opts)
             ) == expected

      assert Binary.to_list(Binary.indices(f64(w()), n, opts)) ==
               Downsampler.indices(w(), n, opts)
    end
  end

  test "validity and segments" do
    validity = <<1, 1, 1, 1, 1, 0, 1, 1, 1, 1, 1, 1>>

    assert Binary.segments(f64(w()), 6, algorithm: :lttb, validity: validity) ==
             {i64([0, 3, 4, 6, 7, 11]), i64([0, 3, 6])}

    assert Binary.segments(i64(irregular()), f64(w()), 6, algorithm: :lttb, max_gap: 10) ==
             {i64([0, 3, 5, 6, 7, 11]), i64([0, 3, 6])}

    assert Binary.segments(<<>>, 6) == {<<>>, i64([0])}
  end

  test "slices of larger binaries at odd offsets" do
    <<_, x::binary-size(96), _::binary>> = <<7, i64(irregular())::binary, 1, 2, 3>>
    <<_::24, y::binary-size(96), _::binary>> = <<7, 7, 7, f64(w())::binary, 1>>
    <<_, validity::binary>> = <<0, 1, 1, 1, 1, 1, 0, 1, 1, 1, 1, 1, 1>>

    for algorithm <- [:lttb, :minmax, :minmax_lttb, :m4, :every_nth] do
      opts = [algorithm: algorithm, validity: validity]

      assert Binary.indices(x, y, 6, opts) ==
               Binary.indices(:binary.copy(x), :binary.copy(y), 6, opts)
    end
  end

  test "packed results" do
    assert Binary.to_list(<<1::little-64, 2::little-64>>) == [1, 2]
    assert_raise ArgumentError, fn -> Binary.to_list(<<1>>) end
    assert_raise ArgumentError, fn -> apply(Binary, :to_list, [[1]]) end
  end

  test "refuses what does not fit" do
    y = f64([1, 2])
    nan = <<0, 0, 0, 0, 0, 0, 0xF8, 0x7F>>

    for {call, message} <- [
          {fn -> Binary.indices(<<1, 2, 3>>, 2) end, ~r/y.*multiple of 8/},
          {fn -> Binary.indices(<<1, 2, 3>>, y, 2) end, ~r/x.*multiple of 8/},
          {fn -> Binary.indices(i64([1]), y, 2) end, ~r/same length/},
          {fn -> Binary.indices(y, 2, validity: <<1>>) end, ~r/validity/},
          {fn -> Binary.indices(y, 2, validity: <<>>) end, ~r/validity/},
          {fn -> Binary.indices(y, 2, validity: [1, 1]) end, ~r/validity/},
          {fn -> Binary.indices(y, 2, y_type: :f32) end, ~r/y_type/},
          {fn -> Binary.indices(y, y, 2, x_type: :u8) end, ~r/x_type/},
          {fn -> Binary.indices(y, 2, x_type: :i64) end, ~r/x_type/},
          {fn -> Binary.indices(y, 2, foo: 1) end, ~r/foo/},
          {fn -> apply(Binary, :indices, [y, 2, :a]) end, ~r/keyword/},
          {fn -> apply(Binary, :indices, [[1.0], 2]) end, ~r/binary/},
          {fn -> apply(Binary, :indices, [<<1::3>>, 2]) end, ~r/binary/},
          {fn -> Binary.indices(y, :a) end, ~r/target/},
          {fn -> Binary.indices(y <> nan, 2) end, ~r/y at row 2/},
          {fn -> Binary.indices(y <> nan, y <> y, 2, x_type: :f64) end, ~r/same length/},
          {fn -> Binary.indices(y <> nan, y <> <<0::64>>, 2, x_type: :f64) end, ~r/x at row 2/}
        ] do
      assert_raise ArgumentError, message, call
    end
  end
end
