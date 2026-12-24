defmodule Downsampler.Reference.Multivariate do
  @moduledoc false
  # LTTB for several columns with one x: each bucket gives one row for all of them. The operations
  # and their order are part of the contract with the Blood backend: do not rearrange them.

  alias Downsampler.Reference.{Lttb, MinMax, Series}

  @small 2.0 ** -400
  @enlarge 2.0 ** 600

  def run(%{ys: [y]} = series, target, config), do: Lttb.run(%{series | y: y}, target, config)

  def run(series, target, config) do
    case signals(series) do
      # All rows are alike, so the first of each bucket.
      [] ->
        inner = for i <- 0..(target - 3)//1, do: start(series, target - 2, i)
        [0 | inner] ++ [series.count - 1]

      # Nothing competes with the only signal. This is LTTB to the last bit.
      [%{y: y}] ->
        Lttb.run(%{series | y: y}, target, config)

      signals ->
        [0 | select(series, signals, Lttb.x_scale(series), target - 2, 0, 0)]
    end
  end

  # The columns that count: those with a weight whose values are not all equal. The scale `sy` keeps
  # areas from overflowing, and `factor` makes those of all columns comparable.
  defp signals(%{blend: blend} = series) do
    signals =
      for {y, weight} <- Enum.zip(series.ys, blend.weights),
          weight != 0.0,
          {low, high} = range(%{series | y: y}),
          low != high,
          do: %{y: y, weight: weight, low: low, high: high, largest: max(abs(low), abs(high))}

    largest = signals |> Enum.map(& &1.largest) |> Enum.max(fn -> 0.0 end)

    for signal <- signals do
      if blend.normalize == :min_max do
        sy = fine_scale(signal)
        Map.merge(signal, %{sy: sy, factor: signal.weight / (signal.high * sy - signal.low * sy)})
      else
        Map.merge(signal, %{sy: Lttb.scale(largest), factor: signal.weight})
      end
    end
  end

  defp range(series) do
    {low, high} = MinMax.extremes(series, 0, series.count - 1)
    {Series.y(series, low), Series.y(series, high)}
  end

  # Half of the range, as the whole could overflow here. Values of a small range are small, as
  # neighbouring floats are further apart otherwise.
  defp fine_scale(%{low: low, high: high, largest: largest}) do
    if high * 0.5 - low * 0.5 < @small * 0.5, do: @enlarge, else: Lttb.scale(largest)
  end

  defp select(series, _, _, buckets, i, _) when i == buckets, do: [series.count - 1]

  defp select(series, signals, sx, buckets, i, a) do
    first = start(series, buckets, i)
    next = start(series, buckets, i + 1)
    # After the final bucket only the last row is left.
    after_next = if i + 1 == buckets, do: series.count, else: start(series, buckets, i + 2)

    size = after_next - next
    ax = Series.x(series, a)
    cx = (series |> offsets(next, size, ax, sx) |> Enum.reduce(0.0, &(&2 + &1))) / size
    offsets = offsets(series, first, next - first, ax, sx)

    scores =
      Enum.reduce(signals, List.duplicate(0.0, next - first), fn signal, scores ->
        %{y: y, sy: sy, factor: factor} = signal
        ay = Series.y(signal, a) * sy
        cy = sum(part(y, next, size), sy, 0.0) / size - ay

        score(
          part(y, first, next - first),
          offsets,
          scores,
          {ay, cx, cy, sy, factor},
          series.blend.score
        )
      end)

    chosen = best(scores, first, -1.0, first)
    [chosen | select(series, signals, sx, buckets, i + 1, chosen)]
  end

  defp start(series, buckets, i), do: div(i * (series.count - 2), buckets) + 1

  defp part(column, first, count), do: binary_part(column, first * 8, count * 8)

  # Integers are subtracted before they become a float, so no digit of a timestamp is lost.
  defp offsets(%{x_type: :index} = series, first, count, ax, _),
    do: for(at <- first..(first + count - 1)//1, do: (series.first + at - ax) / 1)

  defp offsets(%{x_type: :i64, x: x}, first, count, ax, _),
    do: for(<<x::little-signed-64 <- part(x, first, count)>>, do: (x - ax) / 1)

  defp offsets(%{x_type: :f64, x: x}, first, count, ax, sx),
    do: for(<<x::float-little-64 <- part(x, first, count)>>, do: x * sx - ax * sx)

  defp sum(<<y::float-little-64, rest::binary>>, sy, sum), do: sum(rest, sy, sum + y * sy)
  defp sum(<<>>, _, sum), do: sum

  defp score(
         <<y::float-little-64, ys::binary>>,
         [offset | offsets],
         [score | scores],
         triangle,
         by
       ) do
    {ay, cx, cy, sy, factor} = triangle
    part = abs(cx * (y * sy - ay) - offset * cy) * factor
    score = if by == :sum, do: score + part, else: max(score, part)
    [score | score(ys, offsets, scores, triangle, by)]
  end

  defp score(<<>>, [], [], _, _), do: []

  defp best([score | rest], at, best, _) when score > best, do: best(rest, at + 1, score, at)
  defp best([_ | rest], at, best, chosen), do: best(rest, at + 1, best, chosen)
  defp best([], _, _, chosen), do: chosen
end
