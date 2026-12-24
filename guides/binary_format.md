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

## With Vortex

`Vortex.Array.to_buffer!/2` returns the values and a validity in this format, on little-endian
machines. Downsampler does not depend on Vortex, so this example is not tested:

```text
{x, nil} = Vortex.Array.to_buffer!(timestamps)      # i64
{y, validity} = Vortex.Array.to_buffer!(values)     # f64
Downsampler.Binary.indices(x, y, 1000, validity: validity)
```
