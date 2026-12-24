defmodule Downsampler.Reference.Series do
  @moduledoc false
  # Rows without holes, addressed by position from 0. This is all that an algorithm sees.

  @enforce_keys [:x_type, :x, :y, :count]
  # With :index, x is empty and `first` is the index of the first position. A selection for several
  # columns has them all in `ys`, and `blend` tells how they count.
  defstruct [:x_type, :x, :y, :count, first: 0, ys: [], blend: nil]

  @type t :: %__MODULE__{}

  @doc "The x of a position: an integer, or a float for :f64."
  def x(%{x_type: :index, first: first}, at), do: first + at

  def x(%{x_type: :i64, x: x}, at) do
    <<value::little-signed-64>> = binary_part(x, at * 8, 8)
    value
  end

  def x(%{x_type: :f64, x: x}, at) do
    <<value::float-little-64>> = binary_part(x, at * 8, 8)
    value
  end

  def y(%{y: y}, at) do
    <<value::float-little-64>> = binary_part(y, at * 8, 8)
    value
  end

  @doc "The y column from a position on, to be matched one float after the other."
  def y_from(%{y: y}, at), do: binary_part(y, at * 8, byte_size(y) - at * 8)

  @doc """
  The x column from a position on, to be matched one number after the other. For :index, which has
  no column, the index of the position.

  Loops use this and not `x/2`, which makes a slice for each number, and thereby much garbage.
  """
  def x_from(%{x_type: :index, first: first}, at), do: first + at
  def x_from(%{x: x}, at), do: binary_part(x, at * 8, byte_size(x) - at * 8)

  @doc "Some positions as a series of their own."
  def pick(series, positions) do
    %{
      series
      | x_type: if(series.x_type == :index, do: :i64, else: series.x_type),
        x: pick_x(series, positions),
        y: pick_column(series.y, positions),
        ys: Enum.map(series.ys, &pick_column(&1, positions)),
        count: length(positions),
        first: 0
    }
  end

  defp pick_column(column, positions),
    do: for(at <- positions, into: <<>>, do: binary_part(column, at * 8, 8))

  defp pick_x(%{x_type: :index, first: first}, positions),
    do: for(at <- positions, into: <<>>, do: <<first + at::little-signed-64>>)

  defp pick_x(%{x: x}, positions), do: pick_column(x, positions)

  @doc "The rows from `first` to `last` as a series."
  def slice(series, first, last) do
    count = last - first + 1

    %{
      series
      | x:
          if(series.x_type == :index, do: <<>>, else: binary_part(series.x, first * 8, count * 8)),
        y: binary_part(series.y, first * 8, count * 8),
        ys: Enum.map(series.ys, &binary_part(&1, first * 8, count * 8)),
        count: count,
        first: series.first + first
    }
  end
end
