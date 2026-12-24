defmodule Downsampler.Lazy do
  @moduledoc false
  # LTTB for streams. Buckets have a given size, as the number of rows is not known. Between gaps,
  # the first and the last row are kept, and the buckets hold the rows between them. With full
  # buckets this selects what `Downsampler.Reference.Lttb` does, by the same operations.

  alias Downsampler.Input

  # As in Downsampler.Reference.Lttb.
  @large 2.0 ** 400
  @scale 2.0 ** -600

  @doc "A stream of the selected terms. `reader` returns a function for the shape of the first term."
  def stream(rows, size, max_gap, reader) do
    Stream.transform(
      rows,
      fn -> {0, nil, nil, nil} end,
      fn term, {row, read, last_x, stretch} ->
        read = read || reader.(term)
        {x, y, term} = read.(term, row)
        Input.check_x!(x, row)
        if last_x != nil and x < last_x, do: Input.unsorted!(row)
        y = Input.y_float!(y, row)
        {selected, stretch} = add(stretch, x, y, term, size, max_gap)
        {selected, {row + 1, read, x, stretch}}
      end,
      fn {_, _, _, stretch} = state -> {finish(stretch), state} end,
      fn _ -> :ok end
    )
  end

  # A stretch is a flat tuple, as a new one is made for each row:
  #
  #   {a, held, full, bucket, left, rows, largest}
  #
  # `a` is the row selected last, and `held` the newest one, which may be the last of its stretch.
  # `full` is the bucket to select from next. After it comes the open one, number `bucket` from 1,
  # which has `rows` in reverse, the largest |y| of them, and room for `left` more.
  defp add(nil, _, nil, _, _, _), do: {[], nil}
  defp add(nil, x, y, term, size, _), do: {[term], begin({x, y, term}, size)}
  defp add(stretch, _, nil, _, _, _), do: {finish(stretch), nil}

  defp add({a, nil, full, bucket, left, rows, largest} = stretch, x, y, term, size, max_gap) do
    if gap?(elem(a, 0), x, max_gap),
      do: {finish(stretch) ++ [term], begin({x, y, term}, size)},
      else: {[], {a, {x, y, term}, full, bucket, left, rows, largest}}
  end

  # The held row is not the last one, so it goes into the open bucket.
  defp add({a, held, full, bucket, left, rows, largest} = stretch, x, y, term, size, max_gap) do
    {held_x, held_y, _} = held

    cond do
      gap?(held_x, x, max_gap) ->
        {finish(stretch) ++ [term], begin({x, y, term}, size)}

      left > 1 ->
        largest = max(largest, abs(held_y))
        {[], {a, {x, y, term}, full, bucket, left - 1, [held | rows], largest}}

      true ->
        closed = in_order([held | rows], max(largest, abs(held_y)))
        {selected, a} = select(a, full, closed)
        # Bucket i ends with the inner row floor(i * size).
        left = floor((bucket + 1) * size) - floor(bucket * size)
        {selected, {a, {x, y, term}, closed, bucket + 1, left, [], 0.0}}
    end
  end

  defp begin(row, size), do: {row, nil, nil, 1, floor(size), [], 0.0}

  defp finish(nil), do: []
  defp finish({_, nil, _, _, _, _, _}), do: []

  defp finish({a, {_, y, term} = held, full, _, _, rows, largest}) do
    last = {[held], abs(y)}

    if rows == [] do
      {selected, _} = select(a, full, last)
      selected ++ [term]
    else
      open = in_order(rows, largest)
      {first, a} = select(a, full, open)
      {second, _} = select(a, open, last)
      first ++ second ++ [term]
    end
  end

  defp in_order(rows, largest), do: {Enum.reverse(rows), largest}

  # Selects from the full bucket, if there is one, with the rows of the next. Returns the selected
  # terms and the row selected last.
  defp select(a, nil, _), do: {[], a}

  defp select({ax, ay, _}, {[{x, _, _} | _] = rows, largest}, {next_rows, next_largest}) do
    count = length(next_rows)
    sy = scale(max(abs(ay), max(largest, next_largest)))
    # x is sorted, so the largest is at an end.
    {last_x, _, _} = List.last(next_rows)
    sx = scale(max(abs(ax), max(abs(x), abs(last_x))))
    ay = ay * sy
    cx = sum_x(next_rows, ax, sx, 0.0) / count
    cy = sum_y(next_rows, sy, 0.0) / count - ay
    {_, _, term} = chosen = largest_area(rows, {ax, ay, cx, cy, sx, sy}, -1.0, nil)
    {[term], chosen}
  end

  defp sum_x([], _, _, sum), do: sum
  defp sum_x([{x, _, _} | rows], ax, sx, sum), do: sum_x(rows, ax, sx, sum + distance(x, ax, sx))

  defp sum_y([], _, sum), do: sum
  defp sum_y([{_, y, _} | rows], sy, sum), do: sum_y(rows, sy, sum + y * sy)

  defp largest_area([], _, _, chosen), do: chosen

  defp largest_area([{x, y, _} = row | rows], {ax, ay, cx, cy, sx, sy} = triangle, best, chosen) do
    area = abs(cx * (y * sy - ay) - distance(x, ax, sx) * cy)

    if area > best,
      do: largest_area(rows, triangle, area, row),
      else: largest_area(rows, triangle, best, chosen)
  end

  # Integers are subtracted before they become a float, so no digit of a timestamp is lost.
  defp distance(x, ax, _) when is_integer(x) and is_integer(ax), do: (x - ax) / 1
  defp distance(x, ax, sx), do: x * sx - ax * sx

  defp scale(largest) when largest >= @large, do: @scale
  defp scale(_), do: 1.0

  defp gap?(_, _, nil), do: false
  defp gap?(from, to, gap) when is_integer(from) and is_integer(to), do: to - from > gap
  # Half of it, as the whole could overflow.
  defp gap?(from, to, gap), do: to * 0.5 - from * 0.5 > gap * 0.5
end
