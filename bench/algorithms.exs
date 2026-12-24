# mix run bench/algorithms.exs [--rows 100000] [--target 1000] [--data cpu] [--backend blood]
# mix run bench/algorithms.exs --full
#
# Packed input, so that this measures the algorithms and not the conversion of lists.
Code.require_file("datasets.exs", __DIR__)

{opts, []} =
  OptionParser.parse!(System.argv(),
    strict: [rows: :integer, target: :integer, data: :string, backend: :string, full: :boolean]
  )

Bench.Machine.print()
algorithms = [:every_nth, :minmax, :m4, :minmax_lttb, :lttb]
backends = if Downsampler.native_available?(), do: [:blood, :elixir], else: [:elixir]

if opts[:full] do
  # The median of a few calls for each cell. Benchee would take hours for all of them.
  IO.puts("data,rows,target,algorithm,backend,median_us,million_rows_per_s")

  for rows <- [1_000, 10_000, 100_000, 1_000_000, 10_000_000],
      data <- if(rows < 10_000_000, do: Bench.Datasets.names(), else: [:cpu]),
      {x, y} = Bench.Datasets.packed(data, rows),
      target <- [100, 500, 1_000, 2_000],
      algorithm <- algorithms,
      backend <- backends,
      # The time of Elixir depends little on the data and the target.
      backend == :blood or rows <= 10_000 or
        (data == :cpu and target == 1_000 and rows <= 1_000_000) do
    calls = if backend == :blood, do: 15, else: 3

    call = fn ->
      Downsampler.Binary.indices(x, y, target, algorithm: algorithm, backend: backend)
    end

    time = max(1, Bench.Machine.median(calls, call))

    IO.puts(
      Enum.join([data, rows, target, algorithm, backend, time, Float.round(rows / time, 1)], ",")
    )
  end
else
  rows = opts[:rows] || 100_000
  target = opts[:target] || 1_000
  data = String.to_existing_atom(opts[:data] || "cpu")
  backends = if opts[:backend], do: [String.to_existing_atom(opts[:backend])], else: backends
  {x, y} = Bench.Datasets.packed(data, rows)
  IO.puts("#{data}, #{rows} rows, target #{target}\n")

  for(
    backend <- backends,
    algorithm <- algorithms,
    into: %{},
    do:
      {"#{algorithm} #{backend}",
       fn -> Downsampler.Binary.indices(x, y, target, algorithm: algorithm, backend: backend) end}
  )
  |> Benchee.run(warmup: 1, time: 2, memory_time: 0.5, print: [configuration: false])
end
