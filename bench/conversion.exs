# mix run bench/conversion.exs [rows]
#
# Where the time goes with lists: packing, selecting and picking the original terms.
Code.require_file("datasets.exs", __DIR__)
rows = String.to_integer(List.first(System.argv()) || "1000000")
Bench.Machine.print()

{x, y} = Bench.Datasets.packed(:cpu, rows)
points = Bench.Datasets.points({x, y})
{xs, ys} = Enum.unzip(points)
IO.puts("cpu, #{rows} rows, target 1000, median in us\n")

for algorithm <- [:minmax_lttb, :lttb] do
  opts = [algorithm: algorithm]
  indices = Downsampler.Binary.to_list(Downsampler.Binary.indices(x, y, 1000, opts))
  median = &Bench.Machine.median(11, &1)

  for {name, time} <- [
        {"pack points", median.(fn -> Downsampler.Input.pack!(points) end)},
        {"pack columns", median.(fn -> Downsampler.Input.pack!(xs, ys) end)},
        {"select", median.(fn -> Downsampler.Binary.indices(x, y, 1000, opts) end)},
        {"pick points", median.(fn -> Downsampler.Input.pick(:points, points, indices) end)},
        {"all, from points", median.(fn -> Downsampler.downsample(points, 1000, opts) end)},
        {"all, from columns", median.(fn -> Downsampler.downsample(xs, ys, 1000, opts) end)}
      ] do
    IO.puts("#{algorithm}, #{name}: #{time}")
  end
end
