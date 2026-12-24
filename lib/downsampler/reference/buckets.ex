defmodule Downsampler.Reference.Buckets do
  @moduledoc false

  alias Downsampler.Reference.Series

  @doc """
  Splits a series into at most `k` buckets, as {first, last} positions. Empty ones are left out.
  A row on a limit belongs to the earlier bucket, and the last bucket takes all remaining rows.
  """
  def split(series, k, %{bucket_by: :count}) do
    limits = for i <- 1..k, do: div(i * (series.count - 1), k)

    {buckets, _} =
      Enum.flat_map_reduce(limits, 0, fn last, first ->
        if last < first, do: {[], first}, else: {[{first, last}], last + 1}
      end)

    buckets
  end

  def split(series, k, config) do
    {from, to} =
      case config.x_range do
        nil -> {Series.x(series, 0), Series.x(series, series.count - 1)}
        {{_, from}, {_, to}} -> {from, to}
      end

    if from == to,
      do: [{0, series.count - 1}],
      else: split(series, 0, start(series, k, limit(from, to, k), config), k, limit(from, to, k))
  end

  # A stretch may begin far inside of the range. This finds its first bucket by bisection, as many
  # stretches would otherwise walk over the same empty buckets.
  defp start(series, k, limit, %{x_range: {_, _}, gap_policy: :strict}),
    do: bisect(Series.x(series, 0), limit, 1, k)

  defp start(_, _, _, _), do: 1

  defp bisect(_, _, low, high) when low == high, do: low

  defp bisect(x, limit, low, high) do
    middle = div(low + high, 2)

    if limit.(middle) < x,
      do: bisect(x, limit, middle + 1, high),
      else: bisect(x, limit, low, middle)
  end

  defp split(%{count: count}, first, _, _, _) when first == count, do: []
  defp split(%{count: count}, first, k, k, _), do: [{first, count - 1}]

  defp split(series, first, i, k, limit) do
    xs = Series.x_from(series, first)

    case skip(series.x_type, xs, first, series.count, limit.(i)) do
      ^first -> split(series, first, i + 1, k, limit)
      next -> [{first, next - 1} | split(series, next, i + 1, k, limit)]
    end
  end

  # The first position from `at` on that is beyond the limit.
  defp skip(_, _, at, count, _) when at == count, do: at

  defp skip(:i64, <<x::little-signed-64, xs::binary>>, at, count, limit),
    do: if(x <= limit, do: skip(:i64, xs, at + 1, count, limit), else: at)

  defp skip(:f64, <<x::float-little-64, xs::binary>>, at, count, limit),
    do: if(x <= limit, do: skip(:f64, xs, at + 1, count, limit), else: at)

  # The rows after `at` have the integers after x.
  defp skip(:index, x, at, count, limit), do: max(at, min(count, at + limit - x + 1))

  # The upper limit of the i-th bucket, counted from 1. Exact for integers. For floats this form
  # cannot overflow.
  defp limit(from, to, k) when is_integer(from) do
    width = div(to - from, k)
    rest = rem(to - from, k)
    fn i -> from + width * i + div(rest * i, k) end
  end

  defp limit(from, to, k) do
    fn i ->
      t = i / k
      from * (1.0 - t) + to * t
    end
  end
end
