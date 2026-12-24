defmodule Downsampler.Backend do
  @moduledoc false

  alias Downsampler.{Config, Reference}

  @native Downsampler.NativeBuild.decide() == :build

  # Products of row counts must fit into 64 bits.
  @most_rows 2 ** 32 - 1

  @doc "Whether the Blood backend was compiled in."
  def native?, do: @native

  @doc "Selects rows, or raises `ArgumentError` for data that breaks a rule."
  @spec select!(:auto | :blood | :elixir, binary(), binary(), binary(), pos_integer(), Config.t()) ::
          {binary(), binary()}
  def select!(backend, x, y, validity, target, config) do
    rows = div(byte_size(y), 8)

    if rows > @most_rows do
      raise ArgumentError, "at most #{@most_rows} rows are supported, got: #{rows}"
    end

    # More points than rows make no difference, and the native target has 64 bits.
    target = min(target, max(rows, 4))

    result =
      case module!(backend) do
        Reference ->
          isolated(fn -> Reference.select(x, y, validity, target, config) end, rows)

        native ->
          native.select(x, y, validity, target, config)
      end

    case result do
      {:ok, result} -> result
      {:error, problem} -> raise ArgumentError, message(problem)
    end
  end

  # Below this a process gains nothing. The heap is in words, and saves it from growing step by step.
  @isolated_rows 10_000
  @heap 100_000

  @doc """
  Runs a function of the Elixir backend, for many rows in a process of its own.

  The Elixir backend makes much garbage. In the process of the caller, each collection of it can go
  through the list of all points as well, which takes longer than the selection. The new process
  holds only the binaries, which are shared and not copied.
  """
  def isolated(function, rows) when rows < @isolated_rows, do: function.()

  def isolated(function, _) do
    {_, monitor} =
      :erlang.spawn_opt(
        fn ->
          result =
            try do
              {:ok, function.()}
            catch
              kind, reason -> {kind, reason, __STACKTRACE__}
            end

          exit({__MODULE__, result})
        end,
        [:monitor, min_heap_size: @heap]
      )

    receive do
      {:DOWN, ^monitor, _, _, {__MODULE__, {:ok, result}}} ->
        result

      {:DOWN, ^monitor, _, _, {__MODULE__, {kind, reason, stack}}} ->
        :erlang.raise(kind, reason, stack)

      {:DOWN, ^monitor, _, _, reason} ->
        exit(reason)
    end
  end

  @doc "The module that implements a backend."
  def module!(:elixir), do: Reference

  if @native do
    # Once compiled in, a failure to load it is raised. Nothing falls back to Elixir.
    def module!(_), do: Downsampler.Native
  else
    def module!(:auto), do: Reference

    def module!(:blood) do
      raise ArgumentError,
            "the Blood backend was not compiled in. It needs a precompiled library for this " <>
              "system or the Blood compiler. See the guide native_backend, or use backend: :auto"
    end
  end

  defp message({:x_unsorted, row}),
    do: "x must not decrease, but it does at row #{row}. Sort the data first"

  defp message({:x_not_finite, row}), do: "x at row #{row} is NaN or infinite"

  defp message({:y_not_finite, row}),
    do: "y at row #{row} is NaN or infinite. Mark such rows as missing to leave them out"

  defp message(:x_too_wide),
    do: "the first and the last x are too far apart: their difference must fit into 64 bits"
end
