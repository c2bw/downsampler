if Downsampler.native_available?() do
  defmodule Downsampler.IsolatedTest do
    use ExUnit.Case, async: true

    alias Downsampler.VM

    @series """
    alias Downsampler.Binary
    algorithms = [:lttb, :minmax, :minmax_lttb, :m4, :every_nth]
    x = for i <- 1..5000, into: <<>>, do: <<i * 7::little-signed-64>>
    y = for i <- 1..5000, into: <<>>, do: <<rem(i * 7919, 1009) / 7::float-little-64>>
    validity = for i <- 1..5000, into: <<>>, do: <<if(rem(i, 50) == 0, do: 0, else: 1)>>
    """

    @tag timeout: 120_000
    test "any bytes give a result or an ArgumentError" do
      assert {"done\n", 0} =
               VM.run(
                 @series <>
                   """
                   :rand.seed(:exsss, 42)
                   for _ <- 1..20_000 do
                     rows = :rand.uniform(40) - 1
                     # Mostly small numbers: random bits are hardly ever sorted.
                     x = for _ <- 1..rows//1, into: <<>>, do: <<:rand.uniform(3)::little-64>>
                     x = Enum.random([x, :rand.bytes(rows * 8), :rand.bytes(:rand.uniform(99))])
                     y = Enum.random([:rand.bytes(rows * 8), binary_part(<<0::3200>>, 0, rows * 8)])
                     opts = [
                       algorithm: Enum.random(algorithms),
                       backend: :blood,
                       x_type: Enum.random([:i64, :f64]),
                       validity: Enum.random([nil, :rand.bytes(rows), :rand.bytes(3)])
                     ]
                     try do
                       Binary.segments(x, y, 3 + :rand.uniform(20), opts)
                     rescue
                       ArgumentError -> :ok
                     end
                   end
                   IO.puts("done")
                   """
               )
    end

    @tag timeout: 120_000
    test "many processes at once get the results of one" do
      assert {"true\n", 0} =
               VM.run(
                 @series <>
                   """
                   call = fn algorithm ->
                     Binary.segments(x, y, 300, algorithm: algorithm, validity: validity, backend: :blood)
                   end
                   expected = Map.new(algorithms, &{&1, call.(&1)})
                   1..100
                   |> Enum.map(fn i ->
                     Task.async(fn ->
                       for j <- 1..50 do
                         algorithm = Enum.at(algorithms, rem(i + j, 5))
                         call.(algorithm) == expected[algorithm]
                       end
                     end)
                   end)
                   |> Task.await_many(60_000)
                   |> List.flatten()
                   |> Enum.all?()
                   |> IO.inspect()
                   """
               )
    end

    if File.exists?("/proc/self/status") do
      @tag timeout: 120_000
      test "calls that succeed or fail leave no memory behind" do
        {output, 0} =
          VM.run(
            @series <>
              """
              bad = binary_part(y, 0, 8 * 4999) <> <<0, 0, 0, 0, 0, 0, 0xF8, 0x7F>>
              resident = fn ->
                [_, kb] = Regex.run(~r/VmRSS:\\s+(\\d+)/, File.read!("/proc/self/status"))
                :erlang.garbage_collect()
                String.to_integer(kb)
              end
              work = fn calls ->
                for i <- 1..calls do
                  opts = [algorithm: Enum.at(algorithms, rem(i, 5)), validity: validity, backend: :blood]
                  Binary.indices(x, y, 200, opts)
                  # Few points for many gaps, so that they are bridged and rows are copied.
                  Binary.indices(x, y, 20, opts)
                  try do Binary.indices(x, bad, 200, opts) rescue ArgumentError -> :ok end
                end
              end
              work.(2_000)
              before = resident.()
              work.(6_000)
              IO.puts(resident.() - before)
              """
          )

        assert output |> String.trim() |> String.to_integer() < 20_000
      end
    end

    test "input and results outlive a garbage collection" do
      assert {"true\n", 0} =
               VM.run(
                 @series <>
                   """
                   part = binary_part(<<0, y::binary>>, 1, byte_size(y))
                   expected = Binary.indices(:binary.copy(part), 100, backend: :elixir)
                   results = for _ <- 1..200 do
                     result = Binary.indices(part, 100, backend: :blood)
                     :erlang.garbage_collect()
                     _ = :binary.copy(<<255>>, 100_000)
                     result
                   end
                   IO.inspect(Enum.all?(results, &(&1 == expected)))
                   """
               )
    end
  end
end
