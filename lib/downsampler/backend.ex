defmodule Downsampler.Backend do
  @moduledoc false

  alias Downsampler.{Config, Options, Reference}

  @native Downsampler.NativeBuild.decide() == :build

  # Products of row counts must fit into 64 bits.
  @most_rows 2 ** 32 - 1

  @doc "Whether the Blood backend was compiled in."
  def native?, do: @native

  @doc "Selects rows, or raises `ArgumentError` for data that breaks a rule."
  @spec select!(:auto | :blood | :elixir, binary(), binary(), binary(), pos_integer(), Config.t()) ::
          {binary(), binary()}
  def select!(backend, x, y, validity, target, config) do
    rows = rows!(y)
    args = [x, y, validity, limit(target, rows), config]
    backend |> call(:select, args, rows) |> result!(target)
  end

  @doc "Like `select!/6`, with the x and y of the selected rows instead of their indices."
  def downsample!(backend, x, y, validity, target, config) do
    rows = rows!(y)
    args = [x, y, validity, limit(target, rows), config]
    backend |> call(:downsample, args, rows) |> result!(target)
  end

  @doc """
  Selects rows for all columns together, which have as many as x. Returns the indices, or with
  `gather?` x and a list of columns, and the offsets.
  """
  def select_many!(backend, x, ys, validity, target, config, blend, gather?) do
    rows = rows!(x)
    args = [x, ys, validity, limit(target, rows), config, blend, gather?]
    {x, ys, offsets} = backend |> call(:select_many, args, rows) |> result!(target)
    if gather?, do: {x, ys, offsets}, else: {x, offsets}
  end

  @doc "The values at packed indices."
  def gather!(backend, values, indices) do
    case call(backend, :gather, [values, indices], div(byte_size(indices), 8)) do
      {:ok, gathered} ->
        gathered

      {:error, {:index_too_large, position, index}} ->
        raise ArgumentError,
              "index #{index} at position #{position} is beyond the #{div(byte_size(values), 8)} rows"
    end
  end

  @doc "The rows that no mask leaves out. `<<>>` is a mask that leaves out none."
  def in_all!(backend, masks) do
    case Enum.reject(masks, &(&1 == <<>>)) do
      [] -> <<>>
      [first | rest] -> Enum.reduce(rest, first, &call(backend, :both, [&2, &1], byte_size(&1)))
    end
  end

  defp call(backend, function, args, rows),
    do: backend |> module!() |> call_module(function, args, rows)

  defp call_module(Reference, function, args, rows),
    do: isolated(fn -> apply(Reference, function, args) end, rows)

  if @native do
    # Only a binary that is an argument of its own is read without a copy, so the first columns are.
    @slots 32

    defp call_module(native, :select_many, [x, ys | rest], _) do
      {ys, more} = Enum.split(ys, @slots)
      padding = List.duplicate(<<>>, @slots - length(ys))
      apply(native, :select_many, [x | ys] ++ padding ++ [more | rest])
    end

    defp call_module(native, function, args, _), do: apply(native, function, args)
  end

  defp result!({:ok, result}, _), do: result
  defp result!({:error, problem}, target), do: raise(ArgumentError, message(problem, target))

  # More points than rows make no difference, and the native target has 64 bits.
  defp limit(target, rows), do: min(target, max(rows, 4))

  defp rows!(column) do
    rows = div(byte_size(column), 8)

    if rows > @most_rows do
      raise ArgumentError, "at most #{@most_rows} rows are supported, got: #{rows}"
    end

    rows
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

  @doc """
  The least target that strict gaps accept. Selecting with the minimum of the algorithm plans the
  segments, and fails with the number that is needed.
  """
  def minimum_target!(backend, x, y, validity, config) do
    minimum = Options.minimum(config.algorithm)

    case call(backend, :select, [x, y, validity, minimum, config], rows!(y)) do
      {:ok, _} -> minimum
      {:error, {:target_too_small, needed, _}} -> needed
      {:error, problem} -> raise ArgumentError, message(problem)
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

  defp message({:target_too_small, needed, segments}, target) do
    "target of #{target} points is insufficient to preserve #{segments} segments in strict mode; " <>
      "minimum required target is #{needed}"
  end

  defp message(problem, _), do: message(problem)

  defp message({:x_unsorted, row}),
    do: "x must not decrease, but it does at row #{row}. Sort the data first"

  defp message({:x_not_finite, row}), do: "x at row #{row} is NaN or infinite"

  defp message({:y_not_finite, row}),
    do: "y at row #{row} is NaN or infinite. Mark such rows as missing to leave them out"

  defp message({:column_not_finite, column, row}) do
    "column #{column} is NaN or infinite at row #{row}. Mark such rows as missing to leave them out"
  end

  defp message(:x_too_wide),
    do: "the first and the last x are too far apart: their difference must fit into 64 bits"
end
