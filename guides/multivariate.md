# Several columns

A dashboard often shows many signals with the same timestamps. If each is reduced on its own, each
keeps other rows. The multivariate functions select one list of rows for all of them, so all charts
have their points at the same x:

```elixir
iex> times = [0, 5, 10, 15, 20, 25, 30]
iex> cpu = [10, 95, 12, 14, 11, 13, 10]
iex> memory = [4.0e9, 4.2e9, 4.4e9, 9.0e9, 4.3e9, 4.2e9, 4.1e9]
iex> rows = Downsampler.multivariate_indices(times, [cpu, memory], 4)
[0, 1, 3, 6]
iex> Enum.map(rows, &Enum.at(cpu, &1))
[10, 95, 14, 10]
```

`multivariate_segments/4` returns a list for each stretch without a gap. `Downsampler.Binary` has both
for packed columns, and `multivariate_downsample/4`, which returns the values:

```elixir
iex> x = for t <- [0, 5, 10, 15, 20], into: <<>>, do: <<t::little-signed-64>>
iex> cpu = for v <- [10.0, 95.0, 12.0, 14.0, 11.0], into: <<>>, do: <<v::float-little-64>>
iex> memory = for v <- [4.0, 4.2, 4.1, 4.3, 4.2], into: <<>>, do: <<v::float-little-64>>
iex> {x, [cpu, _memory], offsets} = Downsampler.Binary.multivariate_downsample(x, [cpu, memory], 3)
iex> for <<t::little-signed-64 <- x>>, do: t
[0, 5, 20]
iex> for <<v::float-little-64 <- cpu>>, do: v
[10.0, 95.0, 11.0]
iex> Downsampler.Binary.to_list(offsets)
[0, 3]
```

## How it selects

This is LTTB with another score. It is a heuristic of this library. LTTB is defined for one column, and we
know of no published version for several.

The rows are divided into the buckets of LTTB. Let `a` be the row selected before a bucket, and `c` the
average of the next bucket, which has an x and a value for each column. For row `i` and column `j`:

```text
area(i, j)  = | (x_c - x_a) * (y_ij - y_aj) - (x_i - x_a) * (y_cj - y_aj) |

part(i, j)  = weight_j * area(i, j) / (max_j - min_j)      normalize: :min_max
part(i, j)  = weight_j * area(i, j)                        normalize: :none

score(i)    = the largest part(i, j) of all j              score: :max
score(i)    = the sum of part(i, j) over all j             score: :sum
```

The area is twice that of the triangle, which makes no difference. The row with the largest score is
selected for all columns and is `a` for the next bucket. If two are equally good, the earlier one is
taken. x are real distances, so irregular rows are treated as in `lttb/3`.

With one column, the result is exactly that of `lttb/3`.

## Normalization

`:min_max` makes a full swing of one column count as much as a full swing of another, whatever their
units are. The lowest and highest value are those of the stretch between two gaps, not those of the whole
series. So an extreme value in one stretch does not hide the signal in the others.

`:none` is for columns with the same unit, where a large change should count more than a small one.

A column whose values are all equal in a stretch has no say there.

Normalization also makes noise count. A column that hardly changes, but not at all smoothly, competes
with the others at full strength. Give it a lower weight.

## Score

`:max` selects a row that stands out in one column, and other columns cannot outvote it. The order of the
columns does not matter. `:sum` prefers rows where several columns change at once, and small noise in
many columns can add up to more than a spike in one.

## Weights

```elixir
iex> times = Enum.to_list(0..6)
iex> a = [0, 0, 9, 0, 0, 0, 0]
iex> b = [0, 0, 0, 0, 7, 0, 0]
iex> Downsampler.multivariate_indices(times, [a, b], 3, weights: [1, 0.1])
[0, 2, 6]
iex> Downsampler.multivariate_indices(times, [a, b], 3, weights: [0.1, 1])
[0, 4, 6]
```

Only their proportions count, so `[1, 2]` is the same as `[10, 20]`. A column with weight 0 has no say in the
selection, but its missing rows still count, and `multivariate_downsample/4` returns its values.

## Missing values

A row is used only if all columns have a value for it. A row that is `nil` in one column, or 0 in its
validity, is missing for all, and a gap for all. **An outage of one signal is therefore a gap in every
chart.** Select a signal with long outages on its own if you do not want that.

`:max_gap` and `:gap_policy` work on the rows that are left.

## What it does not promise

The target is shared. With many columns, there are fewer points for the shape of each, and no spike is
certain to be kept: each bucket gives one row, and if two columns have a spike in the same bucket, one
of them is lost. Raise the target if that matters, or select each column on its own.

## Why this score

| Way | Result |
| --- | --- |
| Largest normalized area (`:max`) | Keeps what stands out in one column. The default |
| Sum of the areas (`:sum`) | Prefers changes in many columns |
| Euclidean length of the areas | Between the two, without a case where it is clearly better. Not offered |
| Extremes of each column first, then one of the above | With many columns, most rows become candidates and little is saved. Not offered |
| LTTB for each column, then the union | The number of rows depends on the data and can be the target times the columns |

## Cost

The time grows with rows times columns. It takes less than LTTB for each column on its own, see the
[benchmarks](benchmarks.md). Columns are read where they are, and never copied to normalize them, with
two exceptions:

- the native backend copies the columns after the 32nd
- stretches that adaptive gaps join are copied without the rows between them, as for one column
