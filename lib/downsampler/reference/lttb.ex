defmodule Downsampler.Reference.Lttb do
  @moduledoc false
  # Largest triangle three buckets, by Sveinn Steinarsson. The operations and their order are part
  # of the contract with the Blood backend: do not rearrange them.

  alias Downsampler.Reference.Series

  # Floats from 2^400 on are scaled by 2^-600, or the areas could overflow.
  @large 2.0 ** 400
  @scale 2.0 ** -600

  def run(%{count: count}, 2, _config), do: [0, count - 1]

  def run(series, target, _config) do
    context = %{
      series: series,
      last: series.count - 1,
      inner: series.count - 2,
      buckets: target - 2,
      sx: x_scale(series),
      sy: scale(largest(series.y, 0.0))
    }

    [0 | select(context, 0, 0)]
  end

  defp select(%{buckets: i} = context, i, _), do: [context.last]

  defp select(context, i, a) do
    %{series: series, sx: sx, sy: sy} = context
    first = start(context, i)
    next = start(context, i + 1)
    # After the final bucket only the last row is left.
    after_next = if i + 1 == context.buckets, do: context.last + 1, else: start(context, i + 2)

    ax = Series.x(series, a)
    ay = Series.y(series, a) * sy
    size = after_next - next
    xs = Series.x_from(series, next)
    ys = Series.y_from(series, next)
    {sum_x, sum_y} = sums(series.x_type, xs, ys, size, ax, sx, sy, 0.0, 0.0)
    cx = sum_x / size
    cy = sum_y / size - ay

    xs = Series.x_from(series, first)
    ys = Series.y_from(series, first)
    triangle = {ax, ay, cx, cy, sx, sy}
    chosen = largest_area(series.x_type, xs, ys, first, next, triangle, -1.0, first)
    [chosen | select(context, i + 1, chosen)]
  end

  defp start(context, i), do: div(i * context.inner, context.buckets) + 1

  # One clause for each type of x, as they are read in different ways. Integers are subtracted
  # before they become a float, so no digit of a timestamp is lost.

  defp sums(_, _, _, 0, _, _, _, sum_x, sum_y), do: {sum_x, sum_y}

  defp sums(:i64, xs, ys, left, ax, sx, sy, sum_x, sum_y) do
    <<x::little-signed-64, xs::binary>> = xs
    <<y::float-little-64, ys::binary>> = ys
    sums(:i64, xs, ys, left - 1, ax, sx, sy, sum_x + (x - ax) / 1, sum_y + y * sy)
  end

  defp sums(:f64, xs, ys, left, ax, sx, sy, sum_x, sum_y) do
    <<x::float-little-64, xs::binary>> = xs
    <<y::float-little-64, ys::binary>> = ys
    sums(:f64, xs, ys, left - 1, ax, sx, sy, sum_x + (x * sx - ax * sx), sum_y + y * sy)
  end

  defp sums(:index, x, ys, left, ax, sx, sy, sum_x, sum_y) do
    <<y::float-little-64, ys::binary>> = ys
    sums(:index, x + 1, ys, left - 1, ax, sx, sy, sum_x + (x - ax) / 1, sum_y + y * sy)
  end

  defp largest_area(_, _, _, at, stop, _, _, chosen) when at == stop, do: chosen

  defp largest_area(:i64, xs, ys, at, stop, triangle, best, chosen) do
    <<x::little-signed-64, xs::binary>> = xs
    <<y::float-little-64, ys::binary>> = ys
    {ax, ay, cx, cy, _, sy} = triangle
    area = abs(cx * (y * sy - ay) - (x - ax) / 1 * cy)

    if area > best,
      do: largest_area(:i64, xs, ys, at + 1, stop, triangle, area, at),
      else: largest_area(:i64, xs, ys, at + 1, stop, triangle, best, chosen)
  end

  defp largest_area(:f64, xs, ys, at, stop, triangle, best, chosen) do
    <<x::float-little-64, xs::binary>> = xs
    <<y::float-little-64, ys::binary>> = ys
    {ax, ay, cx, cy, sx, sy} = triangle
    area = abs(cx * (y * sy - ay) - (x * sx - ax * sx) * cy)

    if area > best,
      do: largest_area(:f64, xs, ys, at + 1, stop, triangle, area, at),
      else: largest_area(:f64, xs, ys, at + 1, stop, triangle, best, chosen)
  end

  defp largest_area(:index, x, ys, at, stop, triangle, best, chosen) do
    <<y::float-little-64, ys::binary>> = ys
    {ax, ay, cx, cy, _, sy} = triangle
    area = abs(cx * (y * sy - ay) - (x - ax) / 1 * cy)

    if area > best,
      do: largest_area(:index, x + 1, ys, at + 1, stop, triangle, area, at),
      else: largest_area(:index, x + 1, ys, at + 1, stop, triangle, best, chosen)
  end

  @doc "The scale for x, and for a column by its largest number."
  def x_scale(%{x_type: :f64} = series),
    do: scale(max(abs(Series.x(series, 0)), abs(Series.x(series, series.count - 1))))

  def x_scale(_), do: 1.0

  def scale(largest) when largest >= @large, do: @scale
  def scale(_), do: 1.0

  defp largest(<<y::float-little-64, rest::binary>>, largest),
    do: largest(rest, max(largest, abs(y)))

  defp largest(<<>>, largest), do: largest
end
