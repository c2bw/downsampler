# mix run bench/quick.exs [rows]
#
# The native backend in a few seconds, to compare two versions of a kernel. Shows the fastest call,
# as other work on the machine changes medians more than most optimizations do.
Code.require_file("datasets.exs", __DIR__)
rows = String.to_integer(List.first(System.argv()) || "1000000")

for data <- [:cpu, :irregular] do
  {x, y} = Bench.Datasets.packed(data, rows)
  xf = for <<v::little-signed-64 <- x>>, into: <<>>, do: <<v / 1::float-little-64>>

  for algorithm <- [:every_nth, :minmax, :m4, :minmax_lttb, :lttb] do
    opts = [algorithm: algorithm, backend: :blood]
    time = fn call -> Bench.Machine.fastest(60, call) end
    integers = time.(fn -> Downsampler.Binary.indices(x, y, 1000, opts) end)
    floats = time.(fn -> Downsampler.Binary.indices(xf, y, 1000, [x_type: :f64] ++ opts) end)
    index = time.(fn -> Downsampler.Binary.indices(y, 1000, opts) end)

    IO.puts(
      "#{data} #{algorithm}: #{integers} us with i64 x, #{floats} with f64, #{index} without"
    )
  end
end
