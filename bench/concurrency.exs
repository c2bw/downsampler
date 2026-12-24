# mix run bench/concurrency.exs
#
# Many processes that call at once. Shows calls and rows per second, and the memory of the VM.
Code.require_file("datasets.exs", __DIR__)
Bench.Machine.print()
rows = 1_000_000
seconds = 3
{x, y} = Bench.Datasets.packed(:cpu, rows)
IO.puts("minmax_lttb, cpu, #{rows} rows, target 1000, #{seconds} s each\n")

for callers <- [1, 6, 24, 48] do
  before = Bench.Machine.resident()
  stop = System.monotonic_time(:millisecond) + seconds * 1000

  calls =
    1..callers
    |> Enum.map(fn _ ->
      Task.async(fn ->
        Stream.repeatedly(fn -> Downsampler.Binary.indices(x, y, 1000) end)
        |> Enum.reduce_while(0, fn _, calls ->
          if System.monotonic_time(:millisecond) < stop,
            do: {:cont, calls + 1},
            else: {:halt, calls + 1}
        end)
      end)
    end)
    |> Task.await_many(:infinity)
    |> Enum.sum()

  grown = if before, do: Float.round((Bench.Machine.resident() - before) / 1.0e6, 1)

  IO.puts(
    "#{callers} callers: #{round(calls / seconds)} calls/s, " <>
      "#{Float.round(calls * rows / seconds / 1.0e9, 2)} billion rows/s, #{grown} MB more resident"
  )
end
