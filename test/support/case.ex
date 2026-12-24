defmodule Downsampler.Case do
  @moduledoc false
  # Runs a backend on lists, below the public API. Tests loop over `backends/0`.

  alias Downsampler.{Backend, Input, Options}

  def backends, do: if(Downsampler.native_available?(), do: [:elixir, :blood], else: [:elixir])

  @doc "The selected rows, one list for each stretch, or the error of the backend."
  def segments(backend, x, y, target, opts) do
    packed = if x, do: Input.pack!(x, y), else: Input.pack!(y)
    {config, _} = Options.build!(target, packed.x_type, opts)
    select(backend, packed.x, packed.y, packed.validity, target, config)
  end

  @doc "Like `segments/5`, in one list."
  def indices(backend, x, y, target, opts),
    do: Enum.concat(segments(backend, x, y, target, opts))

  def select(backend, x, y, validity, target, config) do
    with {:ok, {indices, offsets}} <- raw(backend, x, y, validity, target, config) do
      rows = for <<row::little-64 <- indices>>, do: row
      [0 | ends] = for <<at::little-64 <- offsets>>, do: at

      {segments, {[], _}} =
        Enum.map_reduce(ends, {rows, 0}, fn stop, {rows, start} ->
          {segment, rows} = Enum.split(rows, stop - start)
          {segment, {rows, stop}}
        end)

      segments
    end
  end

  @doc "What the backend itself returns. The target is limited as in `Backend.select!/6`."
  def raw(backend, x, y, validity, target, config) do
    target = min(target, max(div(byte_size(y), 8), 4))
    Backend.module!(backend).select(x, y, validity, target, config)
  end
end
