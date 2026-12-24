# mix run examples/compare.exs [--rows 50000] [--out examples/compare.html]
#
# Writes one HTML file that compares the algorithms. It needs no network and no other file.

{opts, []} = OptionParser.parse!(System.argv(), strict: [rows: :integer, out: :string])
rows = opts[:rows] || 50_000
out = opts[:out] || Path.join(__DIR__, "compare.html")

# A row every 5 seconds from 2026-01-01, with noise from a fixed seed.
start = 1_767_225_600_000
:rand.seed(:exsss, 42)
noise = for _ <- 1..rows, do: :rand.uniform()
regular = for row <- 0..(rows - 1), do: start + row * 5000

cpu =
  for {noise, row} <- Enum.with_index(noise) do
    spike = if rem(row * 7919, 10_007) < 4, do: 45 + 25 * noise, else: 0
    18 + 8 * :math.sin(row * 12 / rows) + 6 * noise + spike
  end

sine =
  for {noise, row} <- Enum.with_index(noise),
      do: 100 * :math.sin(row * 40 / rows) + 30 * (noise - 0.5)

# Steps of 1 to 9 seconds, and one outage in the middle.
irregular =
  Enum.map_reduce(Enum.with_index(noise), start, fn {noise, row}, time ->
    outage = if row == div(rows * 11, 20), do: rows * 1000, else: 0
    {time, time + 1000 + trunc(noise * 8000) + outage}
  end)
  |> elem(0)

series = [
  {"CPU with short spikes", "%", regular, cpu, []},
  {"Noisy sine", "", regular, sine, []},
  {"Irregular times with an outage", "%", irregular, cpu, [max_gap: 60_000]}
]

algorithms = [
  {"LTTB", :lttb},
  {"MinMaxLTTB", :minmax_lttb},
  {"MinMax", :minmax},
  {"M4", :m4},
  {"EveryNth", :every_nth}
]

floats = fn values -> for v <- values, into: <<>>, do: <<v::float-little-64>> end
integers = fn values -> for v <- values, into: <<>>, do: <<v::little-signed-64>> end

# The median of 15 calls after a warmup.
measure = fn call ->
  for _ <- 1..3, do: call.()
  times = for _ <- 1..15, do: call |> :timer.tc() |> elem(0)
  times |> Enum.sort() |> Enum.at(7)
end

data =
  for {title, unit, xs, ys, series_opts} <- series do
    x = integers.(xs)
    y = floats.(ys)

    results =
      for {name, algorithm} <- algorithms, target <- [100, 500, 1000, 2000] do
        call = fn ->
          Downsampler.Binary.segments(x, y, target, [algorithm: algorithm] ++ series_opts)
        end

        {indices, offsets} = call.()

        %{
          name: name,
          target: target,
          microseconds: measure.(call),
          rows: Downsampler.Binary.to_list(indices),
          offsets: Downsampler.Binary.to_list(offsets)
        }
      end

    # Without max_gap this is one stretch.
    {_, offsets} =
      Downsampler.Binary.segments(x, y, rows, [algorithm: :every_nth] ++ series_opts)

    %{
      title: title,
      unit: unit,
      x: Base.encode64(floats.(Enum.map(xs, &(&1 / 1)))),
      y: Base.encode64(y),
      offsets: Downsampler.Binary.to_list(offsets),
      results: results
    }
  end

json =
  %{
    backend: if(Downsampler.native_available?(), do: "Blood", else: "Elixir"),
    series: data
  }
  |> :json.encode()
  |> IO.iodata_to_binary()

page =
  __DIR__
  |> Path.join("template.html")
  |> File.read!()
  |> String.replace("__DATA__", String.replace(json, "<", "\\u003c"))

File.write!(out, page)
IO.puts("Wrote #{out}, #{div(byte_size(page), 1024)} KB")
