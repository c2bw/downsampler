defmodule Downsampler.Reference.MinMaxLttb do
  @moduledoc false
  # MinMax to preselect, then LTTB, by Jeroen and Jonas Van Der Donckt.

  alias Downsampler.Reference.{Lttb, MinMax, Series}

  def run(series, target, config) do
    if div(series.count, target) > config.ratio,
      do: preselected(series, target, config),
      else: Lttb.run(series, target, config)
  end

  defp preselected(series, target, config) do
    inner = Series.slice(series, 1, series.count - 2)
    extremes = for at <- MinMax.run(inner, target * config.ratio, config), do: at + 1
    positions = [0 | extremes] ++ [series.count - 1]

    if length(positions) < target do
      Lttb.run(series, target, config)
    else
      picked = Lttb.run(Series.pick(series, positions), target, config)
      positions = List.to_tuple(positions)
      Enum.map(picked, &elem(positions, &1))
    end
  end
end
