# Binary format

`Downsampler.Binary` takes columns that are packed already, for example from a file, a socket or
another native library. This skips the conversion from lists, which takes far longer than the
selection.

| Binary | Content |
| --- | --- |
| x | signed 64-bit integers, or 64-bit floats with `x_type: :f64` |
| y | 64-bit floats |
| validity | one byte for each row, 0 if y is missing |
| indices, offsets | unsigned 64-bit integers |

All numbers are little-endian. A binary may start anywhere in a larger one.

```elixir
iex> x = for t <- [0, 10, 20, 500, 510], into: <<>>, do: <<t::little-signed-64>>
iex> y = for v <- [1.0, 9.0, 2.0, 3.0, 4.0], into: <<>>, do: <<v::float-little-64>>
iex> indices = Downsampler.Binary.indices(x, y, 3, algorithm: :lttb)
iex> Downsampler.Binary.to_list(indices)
[0, 1, 4]
iex> {indices, offsets} = Downsampler.Binary.segments(x, y, 5, max_gap: 60)
iex> {Downsampler.Binary.to_list(indices), Downsampler.Binary.to_list(offsets)}
{[0, 1, 2, 3, 4], [0, 3, 5]}
```

Stretch `i` has the indices from offset `i` up to, but not including, offset `i + 1`. Without any
selected row, offsets is a single 0.

## Missing rows

The y of a row whose validity is 0 is ignored, even if it is NaN. Its x is still checked.

```elixir
iex> y = <<1.0::float-little-64, 0::64, 3.0::float-little-64>>
iex> y |> Downsampler.Binary.indices(3, validity: <<1, 0, 1>>) |> Downsampler.Binary.to_list()
[0, 2]
```

## Values instead of indices

`Downsampler.Binary.downsample/4` returns the x and y of the selected rows, and the offsets:

```elixir
iex> x = for t <- [0, 10, 20, 500, 510], into: <<>>, do: <<t::little-signed-64>>
iex> y = for v <- [1.0, 9.0, 2.0, 3.0, 4.0], into: <<>>, do: <<v::float-little-64>>
iex> {x, y, _offsets} = Downsampler.Binary.downsample(x, y, 3, algorithm: :lttb)
iex> for <<t::little-signed-64 <- x>>, do: t
[0, 10, 510]
iex> for <<v::float-little-64 <- y>>, do: v
[1.0, 9.0, 4.0]
```

x keeps its type. Without x, the returned x are the indices of the rows, as unsigned integers.

For other columns, `gather/3` takes the values at packed indices:

```elixir
iex> hosts = for id <- [7, 7, 8, 8, 9], into: <<>>, do: <<id::little-signed-64>>
iex> indices = <<4::little-64, 0::little-64>>
iex> selected = Downsampler.Binary.gather(hosts, indices, type: :i64)
iex> for <<id::little-signed-64 <- selected>>, do: id
[9, 7]
```

It copies 8 bytes for each index and does not look at them, so NaN, -0.0 and integers above 2^53 stay as they
are. Indices may repeat and be in any order. One beyond the last row raises.

## Several columns

`multivariate_indices/4`, `multivariate_segments/4` and `multivariate_downsample/4` take a list of
y columns. `:validity` is then a list as well, with a binary or `nil` for each:

```elixir
iex> f64 = fn values -> for v <- values, into: <<>>, do: <<v::float-little-64>> end
iex> x = for t <- 0..4, into: <<>>, do: <<t::little-signed-64>>
iex> columns = [f64.([1.0, 9.0, 2.0, 3.0, 4.0]), f64.([5.0, 5.0, 0.0, 5.0, 6.0])]
iex> opts = [validity: [nil, <<1, 1, 0, 1, 1>>]]
iex> x |> Downsampler.Binary.multivariate_indices(columns, 5, opts) |> Downsampler.Binary.to_list()
[0, 1, 3, 4]
```

See [several columns](multivariate.md).

## With Vortex

`Vortex.Array.to_buffer!/2` returns the values and a validity in this format, on little-endian
machines. Downsampler does not depend on Vortex, so this example is not tested:

```text
{x, nil} = Vortex.Array.to_buffer!(timestamps)      # i64
{y, validity} = Vortex.Array.to_buffer!(values)     # f64
Downsampler.Binary.indices(x, y, 1000, validity: validity)
```
