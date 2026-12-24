# mix run bench/schedulers.exs
#
# How late a process wakes up that sleeps for 1 ms, while others call the library without pause. A
# native call that blocked ordinary schedulers would show here.
Code.require_file("datasets.exs", __DIR__)
Bench.Machine.print()
{x, y} = Bench.Datasets.packed(:cpu, 1_000_000)

delays = fn ->
  late =
    for _ <- 1..2000 do
      start = System.monotonic_time(:microsecond)
      Process.sleep(1)
      System.monotonic_time(:microsecond) - start - 1000
    end

  late = Enum.sort(late)
  Enum.map_join([50, 99, 100], ", ", &"#{&1}%: #{Enum.at(late, div(1999 * &1, 100))} us")
end

IO.puts("Delay of a process that sleeps for 1 ms\n")
IO.puts("idle: #{delays.()}")

for callers <- [1, 12, 24], algorithm <- [:lttb] do
  pids =
    for _ <- 1..callers do
      spawn(fn ->
        Stream.repeatedly(fn -> Downsampler.Binary.indices(x, y, 1000, algorithm: algorithm) end)
        |> Stream.run()
      end)
    end

  IO.puts("#{callers} callers of #{algorithm}: #{delays.()}")
  Enum.each(pids, &Process.exit(&1, :kill))
  Process.sleep(100)
end
