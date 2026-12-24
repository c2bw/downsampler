defmodule Downsampler.VM do
  @moduledoc false
  # Runs code in a VM of its own, so that a crash fails one test and not all of them.

  @doc "Evaluates `code` there. Returns what it printed and the exit status."
  def run(code) do
    paths = Enum.flat_map(:code.get_path(), &["-pa", to_string(&1)])
    paths = Enum.filter(Enum.chunk_every(paths, 2), fn [_, path] -> path =~ "_build" end)

    System.cmd("elixir", Enum.concat(paths) ++ ["-e", code], stderr_to_stdout: true)
  end
end
