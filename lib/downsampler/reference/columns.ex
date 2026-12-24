defmodule Downsampler.Reference.Columns do
  @moduledoc false
  # Checks the data.

  alias Downsampler.Reference.Series

  @i64_max 2 ** 63 - 1

  @doc "`:ok`, or the first problem. All of x is checked before y."
  def check(series, validity) do
    with :ok <- check_x(series),
         :ok <- check_width(series),
         do: check_column(series.y, validity)
  end

  @doc "Like `check/2` for several columns, one after the other."
  def check_many(series, validity) do
    with :ok <- check_x(series), :ok <- check_width(series) do
      series.ys
      |> Enum.with_index()
      |> Enum.find_value(:ok, fn {y, column} ->
        with {:error, {:y_not_finite, row}} <- check_column(y, validity),
             do: {:error, {:column_not_finite, column, row}},
             else: (:ok -> nil)
      end)
    end
  end

  defp check_column(y, <<>>), do: check_y(y, 0)
  defp check_column(y, validity), do: check_y(y, validity, 0)

  defp check_x(%{x_type: :index}), do: :ok
  defp check_x(%{count: 0}), do: :ok

  defp check_x(%{x_type: :i64, x: <<first::little-signed-64, rest::binary>>}),
    do: check_integers(rest, first, 1)

  defp check_x(%{x_type: :f64, x: <<first::float-little-64, rest::binary>>}),
    do: check_floats(rest, first, 1)

  defp check_x(%{x_type: :f64}), do: {:error, {:x_not_finite, 0}}

  defp check_integers(<<x::little-signed-64, rest::binary>>, previous, row) do
    if x < previous, do: {:error, {:x_unsorted, row}}, else: check_integers(rest, x, row + 1)
  end

  defp check_integers(<<>>, _, _), do: :ok

  # NaN and infinity do not match a float segment.
  defp check_floats(<<x::float-little-64, rest::binary>>, previous, row) do
    if x < previous, do: {:error, {:x_unsorted, row}}, else: check_floats(rest, x, row + 1)
  end

  defp check_floats(<<>>, _, _), do: :ok
  defp check_floats(_, _, row), do: {:error, {:x_not_finite, row}}

  defp check_width(%{x_type: :i64, count: count} = series) when count > 0 do
    if Series.x(series, count - 1) - Series.x(series, 0) > @i64_max,
      do: {:error, :x_too_wide},
      else: :ok
  end

  defp check_width(_), do: :ok

  defp check_y(<<_::float-little-64, rest::binary>>, row), do: check_y(rest, row + 1)
  defp check_y(<<>>, _), do: :ok
  defp check_y(_, row), do: {:error, {:y_not_finite, row}}

  defp check_y(<<_::64, y::binary>>, <<0, validity::binary>>, row),
    do: check_y(y, validity, row + 1)

  defp check_y(<<_::float-little-64, y::binary>>, <<_, validity::binary>>, row),
    do: check_y(y, validity, row + 1)

  defp check_y(<<>>, <<>>, _), do: :ok
  defp check_y(_, _, row), do: {:error, {:y_not_finite, row}}
end
