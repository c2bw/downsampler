# mix run bench/gaps.exs
#
# Adaptive against strict gaps, with none, few, many and thousands of outages.
Code.require_file("datasets.exs", __DIR__)
alias Bench.{Datasets, Machine}
alias Downsampler.Binary
Machine.print()
rows = 1_000_000
{x, y} = Datasets.packed(:cpu, rows)

IO.puts("cpu, #{rows} rows, median in ms\n")

IO.puts(
  "outages,algorithm,backend,target,needed,adaptive,strict,segments_adaptive,segments_strict"
)

for {name, every} <- [none: nil, sparse: 200_000, frequent: 5_000, thousands: 100],
    validity <- [if(every, do: Datasets.outages(rows, every, 10))],
    {algorithm, backend, calls} <- [
      {:minmax_lttb, :blood, 21},
      {:lttb, :blood, 21},
      {:m4, :blood, 21},
      {:lttb, :elixir, 3}
    ],
    Downsampler.native_available?() or backend == :elixir do
  opts = [algorithm: algorithm, backend: backend, validity: validity]
  needed = Binary.minimum_target(x, y, opts)

  for target <- Enum.uniq([1_000, max(1_000, needed), max(1_000, needed * 2)]) do
    segments = fn policy ->
      fn ->
        try do
          {_, offsets} = Binary.segments(x, y, target, [gap_policy: policy] ++ opts)
          div(byte_size(offsets), 8) - 1
        rescue
          ArgumentError -> "refused"
        end
      end
    end

    {adaptive, strict} = {segments.(:adaptive), segments.(:strict)}
    times = Machine.compare([adaptive: adaptive, strict: strict], calls)

    IO.puts(
      Enum.join(
        [name, algorithm, backend, target, needed, times[:adaptive], times[:strict]] ++
          [adaptive.(), strict.()],
        ","
      )
    )
  end
end
