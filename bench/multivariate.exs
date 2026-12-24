# mix run bench/multivariate.exs
#
# One selection for several columns. LTTB for each column on its own is shown for its cost only: it
# gives other rows for each column, and so another chart.
Code.require_file("datasets.exs", __DIR__)
alias Bench.{Datasets, Machine}
alias Downsampler.Binary

# The peak of one call, for the end of this script. In a VM of its own, as memory that earlier calls
# left would be used again and hide it.
with [argument] <- System.argv() do
  columns = if argument == "bridged", do: 8, else: String.to_integer(argument)
  {x, ys} = Datasets.columns(1_000_000, columns)
  gaps = [Datasets.outages(1_000_000, 100, 10) | List.duplicate(nil, columns - 1)]
  opts = if argument == "bridged", do: [validity: gaps], else: []
  :erlang.garbage_collect()
  Process.sleep(1_000)
  peak = Machine.peak(fn -> Binary.multivariate_indices(x, ys, 1_000, opts) end)
  IO.puts(peak && Float.round(peak / 1.0e6, 1))
  System.halt()
end

Machine.print()
native? = Downsampler.native_available?()
backend = if native?, do: :blood, else: :elixir
IO.puts("#{backend}, median in ms\n")

IO.puts(
  "rows,columns,target,shared_max,shared_sum,not_normalized,lttb_for_each,million_values_per_s"
)

measure = fn x, ys, target, calls ->
  shared = fn opts ->
    fn -> Binary.multivariate_indices(x, ys, target, [backend: backend] ++ opts) end
  end

  Machine.compare(
    [
      max: shared.([]),
      sum: shared.(score: :sum),
      none: shared.(normalize: :none),
      each: fn ->
        for y <- ys, do: Binary.indices(x, y, target, algorithm: :lttb, backend: backend)
      end
    ],
    calls
  )
end

for {rows, most, calls} <- [
      {10_000, 32, 21},
      {100_000, 32, 15},
      {1_000_000, 32, 7},
      {10_000_000, 4, 3}
    ],
    native? or rows <= 100_000,
    {x, all} = Datasets.columns(rows, most),
    columns <- Enum.filter([1, 2, 4, 8, 16, 32], &(&1 <= most)),
    ys = Enum.take(all, columns),
    target <- if(columns == 4 and rows < 10_000_000, do: [500, 1_000, 2_000], else: [1_000]) do
  times = measure.(x, ys, target, calls)
  speed = round(rows * columns / times[:max] / 1000)
  IO.puts(Enum.join([rows, columns, target] ++ Keyword.values(times) ++ [speed], ","))
end

if native? do
  IO.puts("\nBoth backends, target 1000, median in ms\n")
  IO.puts("rows,columns,blood,elixir")

  for rows <- [10_000, 100_000], {x, all} = Datasets.columns(rows, 8), columns <- [1, 4, 8] do
    ys = Enum.take(all, columns)

    calls =
      for b <- [:blood, :elixir],
          do: {b, fn -> Binary.multivariate_indices(x, ys, 1_000, backend: b) end}

    IO.puts(Enum.join([rows, columns | Keyword.values(Machine.compare(calls, 5))], ","))
  end
end

IO.puts("\nMemory on top at the peak of one call, 1000000 rows, target 1000, in MB\n")

for {name, argument, columns} <- [
      {"8 columns", "8", 8},
      {"32 columns", "32", 32},
      {"64 columns", "64", 64},
      {"8 columns, one with 10000 outages that are bridged", "bridged", 8}
    ],
    native? do
  {peak, 0} = System.cmd("mix", ["run", "--no-compile", "bench/multivariate.exs", argument])
  IO.puts("#{name}: #{String.trim(peak)}, input #{8 * columns}")
end
