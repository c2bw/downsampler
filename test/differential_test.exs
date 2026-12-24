# Both backends must return the same bits for the same call. One module for each algorithm, so that
# they run at the same time.
if Downsampler.native_available?() do
  for algorithm <- Downsampler.Data.algorithms() do
    defmodule Module.concat(Downsampler.DifferentialTest, Macro.camelize("#{algorithm}")) do
      use ExUnit.Case, async: true
      use ExUnitProperties

      import Downsampler.Case, only: [raw: 6]

      @algorithm algorithm
      @bad [<<0, 0, 0, 0, 0, 0, 0xF8, 0x7F>>, <<0, 0, 0, 0, 0, 0, 0xF0, 0xFF>>]

      @tag timeout: 60_000
      property "#{algorithm}: the same rows" do
        check all call <- Downsampler.Data.call(@algorithm, [:adaptive, :strict]),
                  max_runs: Downsampler.Data.runs(2_000) do
          case both(call, call.x, call.y) do
            {:ok, _} -> :ok
            {:error, {:target_too_small, _, _}} -> assert call.config.gap_policy == :strict
          end
        end
      end

      property "#{algorithm}: the same errors" do
        check all call <- Downsampler.Data.call(@algorithm, [:adaptive, :strict]),
                  call.ys != [],
                  row <- integer(0..(length(call.ys) - 1)),
                  bad <- member_of(@bad ++ [<<-(2 ** 63)::little-signed-64>>, <<-1::64>>]),
                  where <- member_of([:x, :y]),
                  max_runs: 500 do
          {x, y} =
            if where == :x and call.x != <<>>,
              do: {put(call.x, row, bad), call.y},
              else: {call.x, put(call.y, row, bad)}

          both(call, x, y)
        end
      end

      defp both(call, x, y) do
        blood = raw(:blood, x, y, call.validity, call.target, call.config)
        assert blood == raw(:elixir, x, y, call.validity, call.target, call.config)
        blood
      end

      defp put(column, row, value) do
        rest = binary_part(column, row * 8 + 8, byte_size(column) - row * 8 - 8)
        binary_part(column, 0, row * 8) <> value <> rest
      end
    end
  end
end
