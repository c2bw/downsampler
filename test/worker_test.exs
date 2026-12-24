defmodule Downsampler.WorkerTest do
  # From some thousand rows on, the Elixir backend selects in a process of its own. Callers must not
  # notice.
  use ExUnit.Case, async: true

  alias Downsampler.Backend

  @rows 20_000
  defp ys, do: for(i <- 1..@rows, do: rem(i * 7919, 1009))
  defp select(ys, opts \\ []), do: Downsampler.indices(ys, 100, [backend: :elixir] ++ opts)

  test "the size decides whether there is a process" do
    pid = self()
    assert Backend.isolated(fn -> self() end, 100) == pid
    assert Backend.isolated(fn -> self() end, @rows) != pid
  end

  test "the same rows as in the process of the caller" do
    ys = ys()
    packed = Downsampler.Input.pack!(ys)

    for algorithm <- Downsampler.Data.algorithms() do
      {config, _} = Downsampler.Options.build!(100, :index, algorithm: algorithm)
      {:ok, {indices, _}} = Downsampler.Reference.select(<<>>, packed.y, <<>>, 100, config)
      assert select(ys, algorithm: algorithm) == Downsampler.Binary.to_list(indices)
    end
  end

  test "no messages, links or monitors stay, also if the caller traps exits" do
    Process.flag(:trap_exit, true)
    send(self(), :mine)
    before = Process.info(self(), [:links, :monitors])
    assert length(select(ys())) == 100
    assert_raise ArgumentError, ~r/at row 1\./, fn -> select_unsorted() end
    assert Process.info(self(), :messages) == {:messages, [:mine]}
    assert Process.info(self(), [:links, :monitors]) == before
  end

  defp select_unsorted,
    do: Downsampler.lttb([9 | Enum.to_list(2..@rows)], ys(), 9, backend: :elixir)

  @tag :capture_log
  test "a crash, throw or exit reaches the caller as it is" do
    assert_raise KeyError, fn -> Backend.isolated(fn -> raise KeyError, key: :a end, @rows) end
    assert catch_throw(Backend.isolated(fn -> throw(:ball) end, @rows)) == :ball
    assert catch_exit(Backend.isolated(fn -> exit(:gone) end, @rows)) == :gone
    assert catch_exit(Backend.isolated(fn -> Process.exit(self(), :kill) end, @rows)) == :killed
    assert Process.info(self(), :messages) == {:messages, []}
  end
end
