defmodule Bench.Datasets do
  @moduledoc false
  # Deterministic series, as packed columns. The noise comes from a fixed seed.

  @names ~w(cpu memory network walk sine spikes constant irregular)a
  def names, do: @names

  @doc "Packed x in milliseconds and packed y."
  def packed(name, rows, seed \\ 42) do
    state = :rand.seed_s(:exsss, seed)
    build(name, 0, rows, 1_700_000_000_000, 0.0, state, <<>>, <<>>)
  end

  @doc "Packed x, and some packed columns that all differ."
  def columns(rows, count) do
    names = [:cpu, :memory, :network, :walk, :sine, :spikes]

    ys =
      0..(count - 1)
      |> Task.async_stream(
        fn i -> names |> Enum.at(rem(i, 6)) |> packed(rows, 42 + div(i, 6)) |> elem(1) end,
        max_concurrency: 8,
        timeout: :infinity
      )
      |> Enum.map(&elem(&1, 1))

    {times(rows), ys}
  end

  defp times(rows),
    do: for(i <- 0..(rows - 1)//1, into: <<>>, do: <<1_700_000_000_000 + i * 5000::little-64>>)

  @doc "A mask with outages: `length` missing rows in every `every`."
  def outages(rows, every, length) do
    for i <- 0..(rows - 1)//1,
        into: <<>>,
        do: <<if(rem(i, every) >= every - length, do: 0, else: 1)>>
  end

  @doc "The same as points."
  def points({x, y}), do: Enum.zip(integers(x), floats(y))
  def integers(x), do: for(<<v::little-signed-64 <- x>>, do: v)
  def floats(y), do: for(<<v::float-little-64 <- y>>, do: v)

  defp build(_, rows, rows, _, _, _, x, y), do: {x, y}

  defp build(name, row, rows, time, level, state, x, y) do
    {noise, state} = :rand.uniform_s(state)
    {chance, state} = :rand.uniform_s(state)
    {value, level} = value(name, row, level, noise, chance)
    x = <<x::binary, time::little-signed-64>>
    y = <<y::binary, value::float-little-64>>
    build(name, row + 1, rows, time + step(name, noise, chance), level, state, x, y)
  end

  defp step(:irregular, noise, chance) when chance < 0.0005, do: 60_000 + trunc(noise * 600_000)
  defp step(:irregular, noise, _), do: 1 + trunc(noise * 9000)
  defp step(_, _, _), do: 5000

  # Percent, with a daily rhythm and bursts.
  defp value(:cpu, row, level, noise, chance) do
    burst = if chance < 0.001, do: 60.0, else: level * 0.9
    {min(100.0, 15 + 10 * :math.sin(row / 2750) + 5 * noise + burst), burst}
  end

  # Grows and is freed.
  defp value(:memory, _, level, noise, chance) do
    level = if chance < 0.0002, do: 0.0, else: level + noise * 0.01
    {2048 + level * 100, level}
  end

  defp value(:network, _, level, noise, chance) do
    level = if chance < 0.01, do: noise * 1.0e8, else: level * 0.95
    {level + noise * 1.0e5, level}
  end

  defp value(:walk, _, level, noise, _), do: {level + noise - 0.5, level + noise - 0.5}
  defp value(:sine, row, l, noise, _), do: {:math.sin(row / 500) * 100 + noise * 20, l}
  defp value(:spikes, _, l, noise, chance) when chance < 0.0001, do: {500 + noise * 500, l}
  defp value(:spikes, _, l, noise, _), do: {noise, l}
  defp value(:constant, _, l, _, _), do: {42.0, l}

  defp value(:irregular, row, level, noise, chance),
    do: value(:cpu, row, level, noise, chance)
end

defmodule Bench.Machine do
  @moduledoc false
  def print do
    cpu =
      with {:ok, info} <- File.read("/proc/cpuinfo"),
           [_, name] <- Regex.run(~r/model name\s*: (.*)/, info) do
        name
      else
        _ -> to_string(:erlang.system_info(:system_architecture))
      end

    {commit, _} = System.cmd("git", ["describe", "--always", "--dirty"])

    IO.puts("""
    #{cpu}, #{System.schedulers_online()} schedulers
    Elixir #{System.version()}, Erlang/OTP #{System.otp_release()}, downsampler #{String.trim(commit)}
    Native backend: #{Downsampler.native_available?()}
    """)
  end

  @doc "Resident memory in bytes, or nil."
  def resident do
    with {:ok, status} <- File.read("/proc/self/status"),
         [_, kb] <- Regex.run(~r/VmRSS:\s+(\d+)/, status),
         do: String.to_integer(kb) * 1024,
         else: (_ -> nil)
  end

  @doc "Bytes that the VM needs on top while `fun` runs, at the peak, or nil. Linux only."
  def peak(fun) do
    :erlang.garbage_collect()

    with :ok <- File.write("/proc/self/clear_refs", "5"),
         before when before != nil <- resident() do
      fun.()
      [_, kb] = Regex.run(~r/VmHWM:\s+(\d+)/, File.read!("/proc/self/status"))
      max(0, String.to_integer(kb) * 1024 - before)
    else
      _ -> nil
    end
  end

  @doc "The least time of some calls in microseconds: the one that other programs disturbed least."
  def fastest(calls, fun),
    do: 1..calls |> Enum.map(fn _ -> fun |> :timer.tc() |> elem(0) end) |> Enum.min()

  @doc "Medians in milliseconds of `{name, fun}`, which take turns, after a round to warm up."
  def compare(contenders, calls) do
    times =
      for round <- 0..calls, {name, fun} <- contenders, do: {name, round, elem(:timer.tc(fun), 0)}

    for {name, _} <- contenders do
      sorted = Enum.sort(for {^name, round, time} <- times, round > 0, do: time)
      {name, Float.round(Enum.at(sorted, div(calls, 2)) / 1000, 2)}
    end
  end

  @doc "The median time of some calls in microseconds, after a warmup."
  def median(calls, fun) do
    for _ <- 1..max(1, div(calls, 5)), do: fun.()
    times = for _ <- 1..calls, do: fun |> :timer.tc() |> elem(0)
    Enum.at(Enum.sort(times), div(calls, 2))
  end
end
