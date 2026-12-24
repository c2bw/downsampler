# mix run bench/dashboard.exs
#
# A whole request of a dashboard: 30 days of four signals, a row every 5 seconds and some outages,
# to 1,000 points for each chart. Also with many callers, and what other processes notice.
Code.require_file("datasets.exs", __DIR__)
alias Bench.{Datasets, Machine}
alias Downsampler.Binary
Machine.print()
rows = 518_400
{x, _} = Datasets.columns(rows, 1)
names = [:cpu, :memory, :network, :walk]

[cpu, memory, network, disk] =
  ys = for name <- names, do: name |> Datasets.packed(rows) |> elem(1)

# Three outages of all signals, and one of the network only.
mask = fn ranges ->
  for i <- 0..(rows - 1), into: <<>>, do: <<if(Enum.any?(ranges, &(i in &1)), do: 0, else: 1)>>
end

all = [40_000..41_000, 200_000..207_000, 430_000..430_500]
masks = [mask.(all), mask.(all), mask.([300_000..303_000 | all]), mask.(all)]
opts = [validity: masks, gap_policy: :strict, max_gap: 60_000]

shared = fn -> Binary.multivariate_downsample(x, ys, 1_000, opts) end

each = fn ->
  for {y, mask} <- Enum.zip([cpu, memory, network, disk], masks),
      do: Binary.downsample(x, y, 1_000, Keyword.put(opts, :validity, mask))
end

{points, columns, offsets} = shared.()

bytes = byte_size(points) + byte_size(offsets) + Enum.sum(Enum.map(columns, &byte_size/1))

IO.puts("""
#{rows} rows, 4 columns, strict gaps
#{div(byte_size(points), 8)} rows selected in #{length(Binary.to_list(offsets)) - 1} segments
#{Float.round(rows * 40 / 1.0e6, 1)} MB in, #{Float.round(bytes / 1000, 1)} KB out
""")

for {name, ms} <-
      Machine.compare([{"one selection for all", shared}, {"minmax_lttb for each", each}], 51),
    do: IO.puts("#{name}: #{ms} ms")

if Downsampler.native_available?() do
  peak = Machine.peak(shared)
  IO.puts("memory on top at the peak: #{peak && Float.round(peak / 1.0e6, 1)} MB\n")
  seconds = 3

  # How late a process wakes up that sleeps for 1 ms.
  late = fn stop ->
    Stream.repeatedly(fn ->
      start = System.monotonic_time(:microsecond)
      Process.sleep(1)
      System.monotonic_time(:microsecond) - start - 1000
    end)
    |> Enum.take_while(fn _ -> System.monotonic_time(:millisecond) < stop end)
    |> Enum.sort()
  end

  for callers <- [0, 1, 6, 24, 48] do
    before = Machine.resident()
    stop = System.monotonic_time(:millisecond) + seconds * 1000
    sleeper = Task.async(fn -> late.(stop) end)

    calls =
      for(
        _ <- 1..callers//1,
        do:
          Task.async(fn ->
            Enum.count(
              Stream.take_while(Stream.repeatedly(shared), fn _ ->
                System.monotonic_time(:millisecond) < stop
              end)
            )
          end)
      )
      |> Task.await_many(:infinity)
      |> Enum.sum()

    delays = Task.await(sleeper, :infinity)
    at = fn share -> Enum.at(delays, trunc((length(delays) - 1) * share)) end
    grown = before && Float.round((Machine.resident() - before) / 1.0e6, 1)

    IO.puts(
      "#{callers} callers: #{round(calls / seconds)} calls/s, #{grown} MB more resident, " <>
        "others wake up late by #{at.(0.5)} us at the median, #{at.(0.99)} at 99 percent"
    )
  end
end
