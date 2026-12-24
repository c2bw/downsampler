defmodule Downsampler.Input do
  @moduledoc false
  # Lists to packed columns, and selected rows back to the terms of the caller.

  @type shape :: :points | :values | :columns
  @type t :: %{
          x: binary(),
          x_type: :index | :i64 | :f64,
          y: binary(),
          validity: binary(),
          shape: shape()
        }

  @i64_min -(2 ** 63)
  @i64_max 2 ** 63 - 1

  @doc "Packs points or plain values."
  @spec pack!(list()) :: t()
  def pack!([first | _] = points) when is_tuple(first) do
    {x, x_type} = pack_point_x!(points)
    {y, validity} = pack_point_y!(points)
    %{x: x, x_type: x_type, y: y, validity: validity, shape: :points}
  end

  def pack!([first | _] = maps) when is_map(first) do
    {x, x_type} = pack_map_x!(maps)
    {y, validity} = pack_map_y!(maps)
    %{x: x, x_type: x_type, y: y, validity: validity, shape: :points}
  end

  def pack!(values) when is_list(values) do
    {y, validity} = pack_y!(values)
    %{x: <<>>, x_type: :index, y: y, validity: validity, shape: :values}
  end

  @doc "Packs two columns."
  @spec pack!(list(), list()) :: t()
  def pack!(xs, ys) when is_list(xs) and is_list(ys) do
    if length(xs) != length(ys) do
      raise ArgumentError,
            "x and y must have the same length, got: #{length(xs)} and #{length(ys)}"
    end

    {x, x_type} = pack_x!(xs)
    {y, validity} = pack_y!(ys)
    %{x: x, x_type: x_type, y: y, validity: validity, shape: :columns}
  end

  @doc "Packs x and a list of columns, each of which has a validity of its own."
  def pack_many!(xs, columns) do
    if not is_list(xs) or List.improper?(xs), do: raise(ArgumentError, "expected a list of x")
    rows = length(xs)

    packed =
      for {ys, column} <- Enum.with_index(columns) do
        if not is_list(ys) or List.improper?(ys),
          do: raise(ArgumentError, "column #{column} is not a list")

        if length(ys) != rows do
          raise ArgumentError,
                "x and column #{column} must have the same length, got: #{rows} and #{length(ys)}"
        end

        in_column(column, fn -> pack_y!(ys) end)
      end

    {x, x_type} = pack_x!(xs)
    {ys, validities} = Enum.unzip(packed)
    %{x: x, x_type: x_type, ys: ys, validities: validities}
  end

  defp in_column(column, pack) do
    pack.()
  rescue
    error in ArgumentError ->
      reraise ArgumentError, "column #{column}: #{error.message}", __STACKTRACE__
  end

  @doc "Packs rows of any shape, with a function for y and one for x, or nil for the index."
  @spec pack!(list(), (term() -> number()) | nil, (term() -> number() | nil)) :: t()
  def pack!(rows, nil, y) do
    {y, validity} = rows |> Enum.map(y) |> pack_y!()
    %{x: <<>>, x_type: :index, y: y, validity: validity, shape: :points}
  end

  def pack!(rows, x, y) do
    # In one pass, so that each row is looked at once.
    points = Enum.map(rows, &{x.(&1), y.(&1)})
    {x, x_type} = pack_point_x!(points)
    {y, validity} = pack_point_y!(points)
    %{x: x, x_type: x_type, y: y, validity: validity, shape: :points}
  end

  @doc """
  For one row at a time: a function that takes a term and its row and returns `{x, y, term}`, where
  the last is what to return if the row is selected. The first term tells the shape.
  """
  def reader(_, nil, y) when y != nil, do: fn term, row -> {row, y.(term), term} end
  def reader(_, x, y) when y != nil, do: fn term, _ -> {x.(term), y.(term), term} end

  def reader(first, _, _) when is_tuple(first) do
    fn
      {x, y} = term, _ -> {x, y, term}
      other, row -> refuse!(:point_x, row, other)
    end
  end

  def reader(first, _, _) when is_map(first) do
    fn
      %{x: x, y: y} = term, _ -> {x, y, term}
      other, row -> refuse!(:map_x, row, other)
    end
  end

  def reader(_, _, _), do: fn y, row -> {row, y, {row, y}} end

  @doc "Raises if x cannot be used."
  def check_x!(x, _) when is_float(x), do: :ok
  def check_x!(x, _) when is_integer(x) and x >= @i64_min and x <= @i64_max, do: :ok
  def check_x!(x, row) when is_integer(x), do: too_wide!(x, row)
  def check_x!(x, row), do: refuse!(:x, row, x)

  def unsorted!(row) do
    raise ArgumentError, "x must not decrease, but it does at row #{row}. Sort the data first"
  end

  @doc "y as a float, or nil."
  def y_float!(y, _) when is_float(y) or y == nil, do: y

  def y_float!(y, row) when is_integer(y) do
    case to_float(y) do
      {:ok, float} -> float
      :error -> raise ArgumentError, "y at row #{row} is too large for a float"
    end
  end

  def y_float!(y, row), do: refuse!(:y, row, y)

  @doc "The original terms of the selected rows."
  def pick(:points, points, indices), do: take(points, indices, 0)
  def pick(:values, values, indices), do: Enum.zip(indices, take(values, indices, 0))
  def pick(:columns, {xs, ys}, indices), do: {take(xs, indices, 0), take(ys, indices, 0)}

  defp take(_, [], _), do: []
  defp take([row | rows], [at | rest], at), do: [row | take(rows, rest, at + 1)]
  defp take([_ | rows], indices, at), do: take(rows, indices, at + 1)

  # The same functions for a list of numbers and for one side of points. Taking the points apart
  # first would make two more lists.
  for {name, side, pattern} <- [
        {:x, "x", quote(do: value)},
        {:y, "y", quote(do: value)},
        {:point_x, "x", quote(do: {value, _})},
        {:point_y, "y", quote(do: {_, value})},
        {:map_x, "x", quote(do: %{x: value})},
        {:map_y, "y", quote(do: %{y: value})}
      ] do
    # The variable of the pattern, as the clauses below see it.
    pattern =
      Macro.prewalk(pattern, fn
        {:value, _, _} -> Macro.var(:value, __MODULE__)
        other -> other
      end)

    value = Macro.var(:value, __MODULE__)
    integers = :"pack_#{name}_integers!"
    floats = :"pack_#{name}_floats!"
    present = :"pack_#{name}_present!"
    missing = :"pack_#{name}_missing!"

    if side == "x" do
      # All integers, until a float shows up. Then the column is packed again as floats.
      defp unquote(:"pack_#{name}!")(rows), do: unquote(integers)(rows, rows, 0, <<>>)

      defp unquote(integers)([unquote(pattern) | rest], all, row, acc)
           when is_integer(unquote(value)) and unquote(value) >= @i64_min and
                  unquote(value) <= @i64_max do
        unquote(integers)(rest, all, row + 1, <<acc::binary, unquote(value)::little-signed-64>>)
      end

      defp unquote(integers)([], _, _, acc), do: {acc, :i64}

      defp unquote(integers)([unquote(pattern) | rest], all, row, _)
           when is_number(unquote(value)) do
        # Among floats the column has to become floats, which gives the better message.
        if is_float(unquote(value)) or Enum.any?(rest, &float_in?/1),
          do: {unquote(floats)(all, 0, <<>>), :f64},
          else: too_wide!(unquote(value), row)
      end

      defp unquote(integers)([other | _], _, row, _), do: refuse!(unquote(name), row, other)

      defp unquote(floats)([unquote(pattern) | rest], row, acc) when is_float(unquote(value)),
        do: unquote(floats)(rest, row + 1, <<acc::binary, unquote(value)::float-little-64>>)

      defp unquote(floats)([unquote(pattern) | rest], row, acc)
           when is_integer(unquote(value)) do
        unquote(floats)(rest, row + 1, <<acc::binary, exact!(unquote(value), row)::binary>>)
      end

      defp unquote(floats)([], _, acc), do: acc
      defp unquote(floats)([other | _], row, _), do: refuse!(unquote(name), row, other)
    else
      defp unquote(:"pack_#{name}!")(rows), do: unquote(present)(rows, 0, <<>>)

      defp unquote(present)([unquote(pattern) | rest], row, acc) when is_float(unquote(value)),
        do: unquote(present)(rest, row + 1, <<acc::binary, unquote(value)::float-little-64>>)

      defp unquote(present)([unquote(pattern) | rest], row, acc)
           when is_integer(unquote(value)) do
        unquote(present)(rest, row + 1, <<acc::binary, y!(unquote(value), row)::binary>>)
      end

      defp unquote(present)([], _, acc), do: {acc, <<>>}

      # The validity starts with the first missing row.
      defp unquote(present)([unquote(pattern) | _] = rows, row, acc) when unquote(value) == nil,
        do: unquote(missing)(rows, row, acc, :binary.copy(<<1>>, row))

      defp unquote(present)([other | _], row, _), do: refuse!(unquote(name), row, other)

      defp unquote(missing)([unquote(pattern) | rest], row, acc, validity)
           when is_number(unquote(value)) do
        acc = <<acc::binary, y!(unquote(value), row)::binary>>
        unquote(missing)(rest, row + 1, acc, <<validity::binary, 1>>)
      end

      defp unquote(missing)([unquote(pattern) | rest], row, acc, validity)
           when unquote(value) == nil do
        unquote(missing)(rest, row + 1, <<acc::binary, 0::64>>, <<validity::binary, 0>>)
      end

      defp unquote(missing)([], _, acc, validity), do: {acc, validity}
      defp unquote(missing)([other | _], row, _, _), do: refuse!(unquote(name), row, other)
    end
  end

  defp float_in?({value, _}), do: is_float(value)
  defp float_in?(%{x: value}), do: is_float(value)
  defp float_in?(value), do: is_float(value)

  defp too_wide!(x, row) do
    raise ArgumentError, "x at row #{row} does not fit into 64 bits: #{inspect(x)}"
  end

  defp exact!(integer, row) do
    case to_float(integer) do
      {:ok, float} when trunc(float) == integer ->
        <<float::float-little-64>>

      _ ->
        raise ArgumentError,
              "x at row #{row} would lose precision, as other x are floats: #{inspect(integer)}"
    end
  end

  defp y!(number, row), do: <<y_float!(number, row)::float-little-64>>

  defp to_float(integer) do
    {:ok, integer / 1}
  rescue
    ArithmeticError -> :error
  end

  defp refuse!(:point_x, row, {x, _}), do: refuse!(:x, row, x)
  defp refuse!(:point_y, row, {_, y}), do: refuse!(:y, row, y)

  defp refuse!(:map_x, row, %{x: x, y: _}), do: refuse!(:x, row, x)
  defp refuse!(:map_y, row, %{y: y}), do: refuse!(:y, row, y)

  defp refuse!(name, row, other) when name in [:map_x, :map_y] do
    raise ArgumentError, "expected a map with :x and :y at row #{row}, got: #{inspect(other)}"
  end

  defp refuse!(name, row, other) when name in [:point_x, :point_y],
    do: raise(ArgumentError, "expected a point {x, y} at row #{row}, got: #{inspect(other)}")

  defp refuse!(name, row, other),
    do: raise(ArgumentError, "#{name} at row #{row} is not a number: #{inspect(other)}")
end
