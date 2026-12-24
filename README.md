# Downsampler

Downsampler reduces long time series to the points that matter for a chart. It selects rows of your
data and never makes up, moves or averages a point.

```elixir
iex> points = [{1, 10.0}, {2, 15.0}, {3, 12.0}, {4, 90.0}, {5, 14.0}]
iex> Downsampler.lttb(points, 3)
[{1, 10.0}, {4, 90.0}, {5, 14.0}]
```

- LTTB, MinMax, MinMaxLTTB, M4 and EveryNth
- Lists of points, maps, plain values or your own rows, two columns, packed binaries, and streams
- Gaps and missing values are kept as gaps, all of them with `gap_policy: :strict`
- One selection for several signals with the same timestamps
- Native speed with [Blood](https://blood-lang.org), through
  [Hemoplague](https://hex.pm/packages/hemoplague), or pure Elixir. Both select the same rows

## Installation

```elixir
def deps do
  [
    {:downsampler, "~> 0.1.0"}
  ]
end
```

Requires Elixir 1.17 and Erlang/OTP 27 or later. The native backend comes precompiled for Linux, Alpine
included, and for macOS on Apple silicon. Other systems use the pure Elixir backend. See
[the native backend](guides/native_backend.md).

## Use

```elixir
iex> cpu = [{0, 10}, {10, 12}, {20, 95}, {30, 11}, {500, 40}, {510, 42}]
iex> Downsampler.downsample(cpu, 5)
[{0, 10}, {10, 12}, {20, 95}, {30, 11}, {510, 42}]
iex> Downsampler.indices(cpu, 5)
[0, 1, 2, 3, 5]
iex> Downsampler.segments(cpu, 5, max_gap: 60)
[[0, 2, 3], [4, 5]]
```

`downsample/3` uses MinMaxLTTB unless `:algorithm` says otherwise. `indices/3` lets you look up
other columns, and `segments/3` returns a list for each stretch without a gap, so that a chart does
not draw a line across an outage.

Rows can have any shape, and `stream/3` works on streams, also endless ones:

```elixir
iex> rows = [%{at: 1, load: 0.4}, %{at: 2, load: 7.5}, %{at: 3, load: 0.3}]
iex> Downsampler.lttb(rows, 2, x: & &1.at, y: & &1.load)
[%{at: 1, load: 0.4}, %{at: 3, load: 0.3}]
iex> Stream.iterate(0, &(&1 + 1)) |> Downsampler.stream(100) |> Enum.take(3)
[{0, 0}, {1, 1}, {101, 101}]
```

Several signals can share one selection, so that their charts have points at the same times:

```elixir
iex> cpu = [10, 95, 12, 14, 11, 13, 10]
iex> memory = [4.0e9, 4.2e9, 4.4e9, 9.0e9, 4.3e9, 4.2e9, 4.1e9]
iex> Downsampler.multivariate_indices([0, 5, 10, 15, 20, 25, 30], [cpu, memory], 4)
[0, 1, 3, 6]
```

## Which algorithm

| Algorithm | Points | Use it for |
| --- | --- | --- |
| MinMaxLTTB | the target | most charts (default) |
| LTTB | the target | up to some ten thousand rows |
| M4 | at most the target | a line chart that must look like all of the data, with 4 points for each pixel |
| MinMax | at most the target | keeping every extreme |
| EveryNth | the target | comparison only, as it misses spikes |

More in [choosing an algorithm](guides/choosing_an_algorithm.md).

## Speed

Milliseconds for one call with packed input and a target of 1,000, on a Xeon Gold 5118 at 2.3 GHz:

| Algorithm | 100,000 rows, Blood | Elixir | 1,000,000 rows, Blood | Elixir |
| --- | --- | --- | --- | --- |
| EveryNth | 0.18 | 4.3 | 2.6 | 35 |
| MinMax | 0.42 | 13 | 4.1 | 112 |
| M4 | 0.45 | 11 | 2.9 | 112 |
| MinMaxLTTB | 0.73 | 16 | 5.0 | 117 |
| LTTB | 0.99 | 45 | 9.3 | 298 |

One selection for 8 columns of 1,000,000 rows takes 40 ms with Blood.

Lists have to be converted first, which takes longer than the selection. If your numbers are packed
already, use `Downsampler.Binary`.

## Documentation

- [Getting started](guides/getting_started.md)
- [Choosing an algorithm](guides/choosing_an_algorithm.md)
- [Several columns](guides/multivariate.md)
- [Binary format](guides/binary_format.md)
- [Precision and limits](guides/precision_and_limits.md)
- [The native backend](guides/native_backend.md)
- [Benchmarks](guides/benchmarks.md)

`mix run examples/compare.exs` in a checkout writes a page that shows the algorithms side by side, and
`examples/dashboard.exs` one about gaps and several signals.

## Credits

- LTTB: Sveinn Steinarsson, *Downsampling Time Series for Visual Representation*, University of
  Iceland, 2013
- M4: Uwe Jugel, Zbigniew Jerzak, Gregor Hackenbroich and Volker Markl, *M4: A
  Visualization-Oriented Time Series Data Aggregation*, PVLDB 7(10), 2014
- MinMaxLTTB: Jeroen Van Der Donckt, Jonas Van Der Donckt, Michael Rademaker and Sofie Van Hoecke,
  *MinMaxLTTB: Leveraging MinMax-Preselection to Scale LTTB*, 2023,
  [arXiv:2305.00332](https://arxiv.org/abs/2305.00332), and the
  [tsdownsample](https://github.com/predict-idlab/tsdownsample) library,
  [arXiv:2307.05389](https://arxiv.org/abs/2307.05389)

MIT license. See also the [third-party notices](THIRD_PARTY_NOTICES.md).
