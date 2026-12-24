# elixir bench/ex_lttb.exs
#
# LTTB of this library, for lists and streams, against the Hex package ex_lttb, on the same points. This is no dependency of
# the project, so the script installs it for itself.
Mix.install([{:downsampler, path: Path.expand("..", __DIR__)}, {:ex_lttb, "0.3.0"}])
Code.require_file("datasets.exs", __DIR__)
Bench.Machine.print()

target = 1000

tuples = [
  sample_to_x_fun: &elem(&1, 0),
  sample_to_y_fun: &elem(&1, 1),
  xy_to_sample_fun: &{&1, &2}
]

# A process for each call, which holds nothing but its input. In a shared one, the garbage of one
# library would slow down the next. Copying the input is not measured.
alone = fn call ->
  task =
    Task.async(fn ->
      :erlang.garbage_collect()
      call |> :timer.tc() |> elem(0)
    end)

  Task.await(task, :infinity)
end

IO.puts("cpu, target #{target}, median in ms\n")

for {rows, calls} <- [{10_000, 41}, {100_000, 15}, {1_000_000, 5}] do
  {x, y} = Bench.Datasets.packed(:cpu, rows)
  points = Bench.Datasets.points({x, y})
  maps = for {x, y} <- points, do: %{x: x, y: y}

  size = rows / target

  contenders = [
    {"ex_lttb, maps", fn -> ExLTTB.downsample_to(maps, target) end},
    {"ex_lttb, tuples", fn -> ExLTTB.downsample_to(points, target, tuples) end},
    {"downsampler Blood, maps", fn -> Downsampler.lttb(maps, target, backend: :blood) end},
    {"downsampler Elixir, maps", fn -> Downsampler.lttb(maps, target, backend: :elixir) end},
    {"downsampler Blood, tuples", fn -> Downsampler.lttb(points, target, backend: :blood) end},
    {"downsampler Elixir, tuples", fn -> Downsampler.lttb(points, target, backend: :elixir) end},
    {"ex_lttb stream, maps", fn -> maps |> ExLTTB.Stream.downsample(size) |> Enum.to_list() end},
    {"downsampler stream, maps", fn -> maps |> Downsampler.stream(size) |> Enum.to_list() end},
    {"downsampler Blood, packed",
     fn -> Downsampler.Binary.indices(x, y, target, algorithm: :lttb, backend: :blood) end}
  ]

  # In turns, so that other work on the machine disturbs all of them alike. The first round warms up.
  times =
    for round <- 0..calls, {name, call} <- contenders do
      {name, round, alone.(call)}
    end

  IO.puts("#{rows} rows, #{calls} calls each")

  for {name, _} <- contenders do
    sorted = Enum.sort(for {^name, round, time} <- times, round > 0, do: time)
    ms = &Float.round(&1 / 1000, 2)
    median = ms.(Enum.at(sorted, div(calls, 2)))
    IO.puts("  #{name}: #{median} (#{ms.(hd(sorted))} to #{ms.(List.last(sorted))})")
  end
end

IO.puts("\nThe same points selected, of #{target} from 100000 rows")

for data <- Bench.Datasets.names() do
  points = data |> Bench.Datasets.packed(100_000) |> Bench.Datasets.points()
  theirs = ExLTTB.downsample_to(points, target, tuples)
  ours = Downsampler.lttb(points, target)
  same = MapSet.size(MapSet.intersection(MapSet.new(theirs), MapSet.new(ours)))
  IO.puts("  #{data}: #{same}, ex_lttb returned #{length(theirs)}, downsampler #{length(ours)}")
end

counts =
  for rows <- 50..1500//7, target <- 3..(rows - 1)//11 do
    points = for i <- 1..rows, do: {i, rem(i * 7919, 101) / 1}

    {length(ExLTTB.downsample_to(points, target, tuples)) - target,
     length(Downsampler.lttb(points, target)) - target}
  end

IO.puts(
  "\nPoints more or less than the target, in #{length(counts)} combinations of rows and target"
)

IO.puts("  ex_lttb: #{inspect(Enum.frequencies_by(counts, &elem(&1, 0)))}")
IO.puts("  downsampler: #{inspect(Enum.frequencies_by(counts, &elem(&1, 1)))}")
