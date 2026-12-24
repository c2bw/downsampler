# mix run bench/gather.exs
#
# The ways from packed columns to the packed values of the selected rows.
Code.require_file("datasets.exs", __DIR__)
alias Bench.{Datasets, Machine}
alias Downsampler.Binary
Machine.print()
backend = if Downsampler.native_available?(), do: :blood, else: :elixir
IO.puts("cpu, minmax_lttb, #{backend}, median in ms\n")
IO.puts("rows,target,selection,then_elixir_gather,then_native_gather,downsample")

# What one would write without this library.
elixir = fn values, indices ->
  for <<at::little-64 <- indices>>, into: <<>>, do: binary_part(values, at * 8, 8)
end

for rows <- [10_000, 100_000, 1_000_000],
    {x, y} = Datasets.packed(:cpu, rows),
    target <- [500, 1_000, 2_000, div(rows, 2)] do
  opts = [backend: backend]
  select = fn -> Binary.indices(x, y, target, opts) end

  times =
    Machine.compare(
      [
        selection: select,
        elixir: fn ->
          indices = select.()
          {elixir.(x, indices), elixir.(y, indices)}
        end,
        native: fn ->
          indices = select.()
          {Binary.gather(x, indices, [type: :i64] ++ opts), Binary.gather(y, indices, opts)}
        end,
        fused: fn -> Binary.downsample(x, y, target, opts) end
      ],
      51
    )

  IO.puts(Enum.join([rows, target | Keyword.values(times)], ","))
end

IO.puts("\nGathering alone, median in ms\n")
IO.puts("indices,order,elixir,native")
{x, _} = Datasets.packed(:cpu, 1_000_000)

for count <- [1_000, 100_000, 1_000_000], order <- [:ascending, :random] do
  :rand.seed(:exsss, 42)

  indices =
    for i <- 0..(count - 1), into: <<>> do
      at = if order == :random, do: :rand.uniform(1_000_000) - 1, else: div(i * 1_000_000, count)
      <<at::little-64>>
    end

  times =
    Machine.compare(
      [
        elixir: fn -> elixir.(x, indices) end,
        native: fn -> Binary.gather(x, indices, type: :i64, backend: backend) end
      ],
      11
    )

  IO.puts(Enum.join([count, order | Keyword.values(times)], ","))
end
