defmodule Downsampler.GatherTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Downsampler.Case, only: [backends: 0]

  alias Downsampler.{Binary, Data}

  defp i64(xs), do: for(x <- xs, into: <<>>, do: <<x::little-signed-64>>)
  defp f64(xs), do: for(x <- xs, into: <<>>, do: <<x::float-little-64>>)

  for backend <- backends() do
    describe "gather, #{backend}" do
      @opts [backend: backend]

      test "any order, repeated, all, first and last" do
        column = i64([-5, 2 ** 53 + 1, -(2 ** 63), 2 ** 63 - 1])
        opts = [type: :i64] ++ @opts

        assert Binary.gather(column, i64([3, 0, 3, 1]), opts) ==
                 i64([2 ** 63 - 1, -5, 2 ** 63 - 1, 2 ** 53 + 1])

        assert Binary.gather(column, i64([0, 1, 2, 3]), opts) == column
        assert Binary.gather(column, i64([0, 3]), opts) == i64([-5, 2 ** 63 - 1])
      end

      test "nothing" do
        assert Binary.gather(f64([1]), <<>>, @opts) == <<>>
        assert Binary.gather(<<>>, <<>>, @opts) == <<>>
      end

      test "bits stay as they are" do
        nan = <<1, 2, 3, 0, 0, 0, 0xF8, 0x7F>>
        column = <<nan::binary, f64([-0.0, 5.0e-324])::binary, -1::64>>

        for type <- [:f64, :i64, :u64] do
          assert Binary.gather(column, i64([3, 1, 0, 2]), [type: type] ++ @opts) ==
                   <<-1::64, f64([-0.0])::binary, nan::binary, f64([5.0e-324])::binary>>
        end
      end

      test "parts of larger binaries at odd offsets" do
        <<_, column::binary-size(24), _::binary>> = <<9, f64([1, 2, 3])::binary, 9, 9>>
        <<_::24, indices::binary-size(16), _::binary>> = <<9, 9, 9, i64([2, 0])::binary, 9>>
        assert Binary.gather(column, indices, @opts) == f64([3, 1])
      end

      test "an index beyond the rows" do
        for {indices, message} <- [
              {[0, 3], "index 3 at position 1 is beyond the 3 rows"},
              {[2 ** 64 - 1], "index 18446744073709551615 at position 0 is beyond the 3 rows"},
              {[2 ** 61], "index 2305843009213693952 at position 0 is beyond the 3 rows"},
              {[-1], "index 18446744073709551615 at position 0 is beyond the 3 rows"}
            ] do
          assert_raise ArgumentError, message, fn ->
            Binary.gather(f64([1, 2, 3]), i64(indices), @opts)
          end
        end

        assert_raise ArgumentError, fn -> Binary.gather(<<>>, i64([0]), @opts) end
      end
    end

    test "downsample, #{backend}: without x, the x are the indices" do
      y = f64([1, 5, 2, 9, 3])
      opts = [algorithm: :lttb, backend: unquote(backend)]
      assert {x, selected, offsets} = Binary.downsample(y, 3, opts)
      assert {x, offsets} == Binary.segments(y, 3, opts)
      assert selected == Binary.gather(y, x)
      assert Binary.downsample(<<>>, 3, opts) == {<<>>, <<>>, <<0::64>>}
    end

    for algorithm <- Data.algorithms() do
      property "downsample, #{backend} #{algorithm}: the same as segments and gather" do
        check all call <- Data.call(unquote(algorithm), [:adaptive, :strict]), max_runs: 200 do
          config = call.config
          limit = fn {_, value} -> value end

          opts =
            [
              algorithm: config.algorithm,
              backend: unquote(backend),
              gap_policy: config.gap_policy
            ] ++
              if(call.validity == <<>>, do: [], else: [validity: call.validity]) ++
              if(config.max_gap, do: [max_gap: limit.(config.max_gap)], else: []) ++
              case config.x_range do
                nil -> []
                {from, to} -> [x_range: {limit.(from), limit.(to)}]
              end

          {segments, downsample} =
            if config.x_type == :index do
              {fn -> Binary.segments(call.y, call.target, opts) end,
               fn -> Binary.downsample(call.y, call.target, opts) end}
            else
              opts = [x_type: config.x_type] ++ opts

              {fn -> Binary.segments(call.x, call.y, call.target, opts) end,
               fn -> Binary.downsample(call.x, call.y, call.target, opts) end}
            end

          case attempt(segments) do
            {:ok, {indices, offsets}} ->
              gather = &Binary.gather(&1, indices, type: &2, backend: unquote(backend))
              x = if config.x_type == :index, do: indices, else: gather.(call.x, config.x_type)
              assert downsample.() == {x, gather.(call.y, :f64), offsets}

            error ->
              assert attempt(downsample) == error
          end
        end
      end
    end
  end

  if Downsampler.native_available?() do
    property "both backends gather the same" do
      check all column <- binary(max_length: 200),
                indices <- list_of(integer(0..26)),
                max_runs: 1_000 do
        column = binary_part(column, 0, div(byte_size(column), 8) * 8)

        [a, b] =
          for b <- [:blood, :elixir],
              do: attempt(fn -> Binary.gather(column, i64(indices), backend: b) end)

        assert a == b
      end
    end
  end

  test "refuses what does not fit" do
    for {call, message} <- [
          {fn -> Binary.gather(<<1, 2, 3>>, <<>>) end, ~r/the column must be a multiple of 8/},
          {fn -> Binary.gather(<<>>, <<1, 2, 3>>) end, ~r/the indices must be a multiple of 8/},
          {fn -> apply(Binary, :gather, [[1], <<>>]) end, ~r/must be a binary/},
          {fn -> apply(Binary, :gather, [<<>>, [0]]) end, ~r/must be a binary/},
          {fn -> Binary.gather(<<>>, <<>>, type: :f32) end, ~r/:type must be/},
          {fn -> Binary.gather(<<>>, <<>>, foo: 1) end, ~r/unknown option :foo/},
          {fn -> Binary.gather(<<>>, <<>>, backend: :rust) end, ~r/:backend/},
          {fn -> apply(Binary, :gather, [<<>>, <<>>, :f64]) end, ~r/keyword/}
        ] do
      assert_raise ArgumentError, message, call
    end
  end

  defp attempt(call) do
    {:ok, call.()}
  rescue
    error in ArgumentError -> {:error, error.message}
  end
end
