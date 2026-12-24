# mix run examples/dashboard.exs [--rows 8000] [--out examples/dashboard.html]
#
# Writes one HTML file about strict gaps and one selection for several signals. It needs no network
# and no other file.
alias Downsampler.Binary

{opts, []} = OptionParser.parse!(System.argv(), strict: [rows: :integer, out: :string])
rows = opts[:rows] || 8_000
out = opts[:out] || Path.join(__DIR__, "dashboard.html")

# A row every 5 seconds from 2026-01-01, with noise from a fixed seed.
start = 1_767_225_600_000
:rand.seed(:exsss, 42)
at = fn part -> trunc(rows * part) end
near = fn row, part, width -> abs(row - at.(part)) < width end

signals =
  for row <- 0..(rows - 1) do
    noise = :rand.uniform()

    cpu =
      cond do
        near.(row, 0.23, 2) -> 93 + noise
        near.(row, 0.61, 2) -> 78 + noise
        true -> 18 + 8 * :math.sin(row * 12 / rows) + 5 * noise
      end

    # Grows and is freed, in bytes.
    memory = 6.0e9 + 4.0e9 * :math.fmod(row * 2.6 / rows, 1.0) + 5.0e8 * :rand.uniform()

    network =
      if near.(row, 0.42, 3) or near.(row, 0.86, 3),
        do: 9.0e6 + 1.0e6 * noise,
        else: 1.2e6 + 8.0e5 * :rand.uniform()

    {cpu, memory, network}
  end

floats = fn values -> for v <- values, into: <<>>, do: <<v / 1::float-little-64>> end
times = for row <- 0..(rows - 1), do: start + row * 5000
x = for t <- times, into: <<>>, do: <<t::little-signed-64>>
[cpu, memory, network] = columns = for i <- 0..2, do: floats.(Enum.map(signals, &elem(&1, i)))

unpack = fn {indices, offsets} ->
  %{rows: Binary.to_list(indices), offsets: Binary.to_list(offsets)}
end

# 24 short outages, and one long one.
outage = fn row ->
  rem(row, div(rows, 24)) < div(rows, 100) or (row > at.(0.7) and row < at.(0.76))
end

validity = for row <- 0..(rows - 1), into: <<>>, do: <<if(outage.(row), do: 0, else: 1)>>

gaps =
  for target <- [40, 60, 200], policy <- [:adaptive, :strict] do
    opts = [algorithm: :lttb, validity: validity, gap_policy: policy]

    result =
      try do
        unpack.(Binary.segments(x, cpu, target, opts))
      rescue
        error in ArgumentError -> %{error: error.message}
      end

    Map.merge(result, %{target: target, policy: policy})
  end

ways = [
  {"shared", "One selection, normalized", []},
  {"none", "One selection, not normalized", [normalize: :none]},
  {"weights", "One selection, CPU with a hundredth of the weight", [weights: [0.01, 1, 1]]}
]

shared =
  for target <- [30, 60, 200], {id, label, way} <- ways do
    result = unpack.(Binary.multivariate_segments(x, columns, target, way))
    %{id: id, label: label, target: target, results: List.duplicate(result, 3)}
  end

each =
  for target <- [30, 60, 200] do
    results = for y <- columns, do: unpack.(Binary.segments(x, y, target, algorithm: :lttb))
    %{id: "each", label: "LTTB for each signal on its own", target: target, results: results}
  end

{_, whole} = Binary.segments(x, cpu, rows, algorithm: :every_nth, validity: validity)
encode = &Base.encode64/1

json =
  %{
    x: encode.(floats.(times)),
    needed: Binary.minimum_target(x, cpu, algorithm: :lttb, validity: validity),
    present: for({v, i} <- Enum.with_index(:binary.bin_to_list(validity)), v == 1, do: i),
    whole: Binary.to_list(whole),
    gaps: gaps,
    signals: [
      %{title: "CPU", unit: "%", per: 1, y: encode.(cpu)},
      %{title: "Memory", unit: " GB", per: 1.0e9, y: encode.(memory)},
      %{title: "Network", unit: " MB/s", per: 1.0e6, y: encode.(network)}
    ],
    selections: shared ++ each
  }
  |> :json.encode()
  |> IO.iodata_to_binary()

page =
  __DIR__
  |> Path.join("dashboard_template.html")
  |> File.read!()
  |> String.replace("__DATA__", String.replace(json, "<", "\\u003c"))

File.write!(out, page)
IO.puts("Wrote #{out}, #{div(byte_size(page), 1024)} KB")
