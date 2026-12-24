defmodule Downsampler.Multivariate do
  @moduledoc false
  # Selections for several columns with one x. Turns lists or binaries into checked columns and one
  # mask for the whole rows, and calls the backend.

  alias Downsampler.{Backend, Input, Options}

  @doc "Selects from lists. Returns the packed indices and offsets."
  def lists(xs, columns, target, opts) do
    columns!(columns)
    {blend, opts} = Options.blend!(opts, length(columns))
    packed = Input.pack_many!(xs, columns)

    # Without rows nothing tells the type of x, so options with integers and floats are both right.
    x_type = if xs == [], do: :f64, else: packed.x_type
    {config, backend} = Options.build!(target, x_type, opts)
    validity = Backend.in_all!(backend, packed.validities)
    Backend.select_many!(backend, packed.x, packed.ys, validity, target, config, blend, false)
  end

  @doc """
  Selects from checked binaries, with a mask or `<<>>` for each column. Returns the indices and
  offsets, or with `gather?` x, the columns and the offsets.
  """
  def packed(x, x_type, ys, validities, target, opts, gather?) do
    {blend, opts} = Options.blend!(opts, length(ys))
    {config, backend} = Options.build!(target, x_type, opts)
    validity = Backend.in_all!(backend, validities)
    Backend.select_many!(backend, x, ys, validity, target, config, blend, gather?)
  end

  @doc "Raises if there is no list of at least one column."
  def columns!([_ | _] = columns) do
    if List.improper?(columns), do: refuse!(columns), else: :ok
  end

  def columns!(other), do: refuse!(other)

  defp refuse!([]), do: raise(ArgumentError, "expected at least one column, got none")
  defp refuse!(_), do: raise(ArgumentError, "expected a list of columns")
end
