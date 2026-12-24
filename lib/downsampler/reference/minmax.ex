defmodule Downsampler.Reference.MinMax do
  @moduledoc false

  alias Downsampler.Reference.{Buckets, Series}

  def run(series, target, config) do
    series
    |> Buckets.split(div(target, 2), config)
    |> Enum.flat_map(fn {first, last} ->
      case extremes(series, first, last) do
        {same, same} -> [same]
        {low, high} -> [min(low, high), max(low, high)]
      end
    end)
  end

  @doc "The positions of the first minimum and the first maximum."
  def extremes(series, first, last) do
    <<y::float-little-64, rest::binary>> = Series.y_from(series, first)
    extremes(rest, first + 1, last, y, first, y, first)
  end

  defp extremes(_, at, last, _, low_at, _, high_at) when at > last, do: {low_at, high_at}

  defp extremes(<<y::float-little-64, rest::binary>>, at, last, low, low_at, high, high_at) do
    cond do
      y < low -> extremes(rest, at + 1, last, y, at, high, high_at)
      y > high -> extremes(rest, at + 1, last, low, low_at, y, at)
      true -> extremes(rest, at + 1, last, low, low_at, high, high_at)
    end
  end
end
