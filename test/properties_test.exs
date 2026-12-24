for backend <- Downsampler.Case.backends(), algorithm <- Downsampler.Data.algorithms() do
  defmodule Module.concat([
              Downsampler.PropertiesTest,
              Macro.camelize("#{backend}"),
              Macro.camelize("#{algorithm}")
            ]) do
    use ExUnit.Case, async: true
    use ExUnitProperties

    import Downsampler.Case, only: [select: 6]
    import Downsampler.PropertyChecks

    @backend backend
    @algorithm algorithm

    @tag timeout: 60_000
    property "#{backend} #{algorithm} keeps its contract" do
      check all call <- Downsampler.Data.call(@algorithm), max_runs: 500 do
        copies = {:binary.copy(call.x), :binary.copy(call.y), :binary.copy(call.validity)}
        segments = run(call)
        rows = Enum.concat(segments)
        present = present(call)

        assert rows == rows |> Enum.sort() |> Enum.uniq()
        assert MapSet.subset?(MapSet.new(rows), MapSet.new(present))
        assert length(rows) <= call.target
        assert [] not in segments
        assert segments == run(call)
        assert copies == {call.x, call.y, call.validity}
        if call.target >= length(present), do: assert(rows == present)

        # Gaps take at most half of the target.
        if call.target < length(present) and call.config.x_range == nil do
          minimum = Downsampler.Options.minimum(@algorithm)
          assert length(segments) <= minimum + div(call.target, 2)
        end

        promises(@algorithm, call, segments, present)
      end
    end

    defp run(call),
      do: select(@backend, call.x, call.y, call.validity, call.target, call.config)
  end
end
