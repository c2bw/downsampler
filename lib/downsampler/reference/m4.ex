defmodule Downsampler.Reference.M4 do
  @moduledoc false

  alias Downsampler.Reference.{Buckets, MinMax}

  def run(series, target, config) do
    series
    |> Buckets.split(div(target, 4), config)
    |> Enum.flat_map(fn {first, last} ->
      {low, high} = MinMax.extremes(series, first, last)
      Enum.dedup([first, min(low, high), max(low, high), last])
    end)
  end
end
