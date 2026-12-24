# Getting started

## Shapes of data

```elixir
iex> Downsampler.lttb([{1, 10}, {2, 15}, {3, 12}, {4, 90}, {5, 14}], 3)
[{1, 10}, {4, 90}, {5, 14}]
iex> Downsampler.lttb([1, 2, 3, 4, 5], [10, 15, 12, 90, 14], 3)
{[1, 4, 5], [10, 90, 14]}
iex> Downsampler.lttb([10, 15, 12, 90, 14], 3)
[{0, 10}, {3, 90}, {4, 14}]
```

Plain values come back with their index, as they would lose their place otherwise.

Maps with `:x` and `:y` work as they are. For rows of any other shape, give functions that take x and y
from a row. You get your rows back:

```elixir
iex> rows = [
...>   %{at: ~U[2026-01-01 00:00:00Z], load: 0.4},
...>   %{at: ~U[2026-01-01 00:00:10Z], load: 0.5},
...>   %{at: ~U[2026-01-01 00:00:20Z], load: 7.5},
...>   %{at: ~U[2026-01-01 00:00:30Z], load: 0.3}
...> ]
iex> selected = Downsampler.lttb(rows, 3, x: &DateTime.to_unix(&1.at, :millisecond), y: & &1.load)
iex> Enum.map(selected, & &1.load)
[0.4, 7.5, 0.3]
```

x is any number that does not decrease: seconds, milliseconds, nanoseconds or a float. Without `:x`, it
is the index of the row.

## The target

The target is a limit for the number of points. A chart 800 pixels wide needs no more than some
1,600 with MinMaxLTTB, or 3,200 with M4. If there are no more rows than that, all are returned.

## Gaps

A `nil` as y is a missing measurement, and with `:max_gap` a jump in x is a gap too:

```elixir
iex> Downsampler.segments([1, 5, 2, nil, 7, 3, 9], 5, algorithm: :lttb)
[[0, 1, 2], [4, 6]]
iex> Downsampler.segments([{0, 1}, {10, 2}, {500, 3}, {510, 4}], 4, max_gap: 60)
[[0, 1], [2, 3]]
```

Draw each list as a line of its own. The other functions return the same rows without the grouping.

The target covers all stretches together. Each stretch gets the least that its algorithm needs, and
the rest is shared by number of rows. Gaps may cost at most half of the target, so that a part with
many short gaps does not take the points of the others. Beyond that the shortest gaps are bridged,
and all gaps of the same length together. A bridged gap no longer splits `segments/3`, so a chart
draws a line across it. With a higher target, more gaps are kept.

## A chart with a fixed axis

`minmax/3` and `m4/3` take `:x_range`, which lays their buckets over the axis of the chart and not
over the data. Buckets then stay in place while new rows arrive, as long as the range does:

```elixir
iex> Downsampler.minmax([{2, 1}, {3, 9}, {6, 4}, {7, 5}, {12, 0}], 4, x_range: {0, 10})
[{2, 1}, {3, 9}, {6, 4}, {7, 5}]
```

## Streams

`Downsampler.stream/3` runs LTTB on a stream and returns a stream. It takes a bucket size instead of a
target and selects one row from each bucket:

```elixir
iex> readings = Stream.iterate(0, &(&1 + 1)) |> Stream.map(&%{at: &1 * 10, load: rem(&1, 7)})
iex> readings |> Downsampler.stream(50, x: & &1.at, y: & &1.load) |> Enum.take(3) |> Enum.map(& &1.at)
[0, 60, 560]
```

It holds about two buckets in memory. A row is returned once the bucket after it is full, so with
large buckets a live chart lags behind. For data that is in a list already, `lttb/3` is
faster with the native backend.

## Errors

Data that breaks a rule raises, with the row:

```elixir
iex> Downsampler.lttb([{1, 0}, {3, 0}, {2, 0}], 2)
** (ArgumentError) x must not decrease, but it does at row 2. Sort the data first
```
