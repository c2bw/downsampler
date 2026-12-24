defmodule Downsampler.Binary do
  @moduledoc """
  The same algorithms for numbers that are packed in binaries.

      iex> y = for v <- [10.0, 15.0, 12.0, 90.0, 14.0], into: <<>>, do: <<v::float-little-64>>
      iex> indices = Downsampler.Binary.indices(y, 3, algorithm: :lttb)
      iex> indices
      <<0::little-64, 3::little-64, 4::little-64>>
      iex> Downsampler.Binary.to_list(indices)
      [0, 3, 4]

  The numbers are not converted to Elixir terms. The native backend reads them where they are.

  ## Format

  | Binary | Content |
  | --- | --- |
  | x | signed 64-bit integers, or 64-bit floats with `x_type: :f64` |
  | y | 64-bit floats |
  | validity | one byte for each row, 0 if the row is missing |
  | indices | unsigned 64-bit integers |
  | offsets | unsigned 64-bit integers |

  All numbers are little-endian. Binaries need no alignment, so parts of larger ones are fine. They
  are only read, and nothing refers to them after the call. Results are new binaries.

  ## Options

  Those of `Downsampler`, and

    * `:x_type` - `:i64`, the default, or `:f64`. Only with x.
    * `:y_type` - `:f64`
    * `:validity` - the binary described above. The y of a missing row is ignored. Without it, no
      row is missing.
  """

  alias Downsampler.{Backend, Multivariate, Options}

  @doc """
  The packed indices of the selected rows.

  Takes `y, target, options`, where x is the index of a row, or `x, y, target`.

      iex> x = for t <- [1, 2, 3, 4, 50], into: <<>>, do: <<t::little-signed-64>>
      iex> y = for v <- [1.0, 5.0, 2.0, 3.0, 4.0], into: <<>>, do: <<v::float-little-64>>
      iex> x |> Downsampler.Binary.indices(y, 4, algorithm: :m4) |> Downsampler.Binary.to_list()
      [0, 1, 4]
  """
  @spec indices(binary(), pos_integer(), keyword()) :: binary()
  @spec indices(binary(), binary(), pos_integer()) :: binary()
  def indices(y, target, opts \\ [])
  def indices(x, y, target) when is_bitstring(y), do: indices(x, y, target, [])
  def indices(y, target, opts), do: y |> select(target, opts) |> elem(0)

  @doc "`indices/3` with x and options."
  @spec indices(binary(), binary(), pos_integer(), keyword()) :: binary()
  def indices(x, y, target, opts), do: x |> select(y, target, opts) |> elem(0)

  @doc """
  The packed indices, and the offsets of the stretches without a gap.

  Stretch `i`, from 0, has the indices from offset `i` up to, but not including, offset `i + 1`.
  There is one offset more than stretches, as in the lists of Apache Arrow.

      iex> y = for v <- [1.0, 5.0, 0.0, 3.0], into: <<>>, do: <<v::float-little-64>>
      iex> {indices, offsets} = Downsampler.Binary.segments(y, 4, validity: <<1, 1, 0, 1>>)
      iex> {Downsampler.Binary.to_list(indices), Downsampler.Binary.to_list(offsets)}
      {[0, 1, 3], [0, 2, 3]}
  """
  @spec segments(binary(), pos_integer(), keyword()) :: {binary(), binary()}
  @spec segments(binary(), binary(), pos_integer()) :: {binary(), binary()}
  def segments(y, target, opts \\ [])
  def segments(x, y, target) when is_bitstring(y), do: segments(x, y, target, [])
  def segments(y, target, opts), do: select(y, target, opts)

  @doc "`segments/3` with x and options."
  @spec segments(binary(), binary(), pos_integer(), keyword()) :: {binary(), binary()}
  def segments(x, y, target, opts), do: select(x, y, target, opts)

  @doc """
  Like `segments/3`, with the x and y of the selected rows instead of their indices.

  Returns `{x, y, offsets}`. The numbers are copied bit by bit. This takes `y, target, options`, where
  the x that it returns are the indices of the rows, as unsigned 64-bit integers, or
  `x, y, target`.

      iex> x = for t <- [1, 2, 3, 4, 50], into: <<>>, do: <<t::little-signed-64>>
      iex> y = for v <- [1.0, 5.0, 2.0, 3.0, 4.0], into: <<>>, do: <<v::float-little-64>>
      iex> {x, y, offsets} = Downsampler.Binary.downsample(x, y, 4, algorithm: :lttb, max_gap: 9)
      iex> for <<t::little-signed-64 <- x>>, do: t
      [1, 2, 4, 50]
      iex> for <<v::float-little-64 <- y>>, do: v
      [1.0, 5.0, 3.0, 4.0]
      iex> Downsampler.Binary.to_list(offsets)
      [0, 3, 4]
  """
  @spec downsample(binary(), pos_integer(), keyword()) :: {binary(), binary(), binary()}
  @spec downsample(binary(), binary(), pos_integer()) :: {binary(), binary(), binary()}
  def downsample(y, target, opts \\ [])
  def downsample(x, y, target) when is_bitstring(y), do: downsample(x, y, target, [])
  def downsample(y, target, opts), do: y |> input!(opts) |> gathered(target)

  @doc "`downsample/3` with x and options."
  @spec downsample(binary(), binary(), pos_integer(), keyword()) ::
          {binary(), binary(), binary()}
  def downsample(x, y, target, opts), do: x |> input!(y, opts) |> gathered(target)

  defp gathered({x, x_type, y, validity, opts}, target) do
    {config, backend} = Options.build!(target, x_type, opts)
    Backend.downsample!(backend, x, y, validity, target, config)
  end

  @doc """
  The values of a column at packed indices.

      iex> column = for v <- [10, 20, 30], into: <<>>, do: <<v::little-signed-64>>
      iex> indices = <<2::little-64, 0::little-64, 2::little-64>>
      iex> selected = Downsampler.Binary.gather(column, indices, type: :i64)
      iex> for <<v::little-signed-64 <- selected>>, do: v
      [30, 10, 30]

  Use it for other columns of the selected rows. The indices may be in any order and may repeat, and
  the values come in their order. An index beyond the last row raises.

  ## Options

    * `:type` - `:f64`, the default, `:i64` or `:u64`. All have 8 bytes, which are copied as they
      are, so also NaN, -0.0 and integers above 2^53 stay the same.
    * `:backend` - as in `Downsampler`
  """
  @spec gather(binary(), binary(), keyword()) :: binary()
  def gather(values, indices, opts \\ []) do
    if not Keyword.keyword?(opts),
      do: raise(ArgumentError, "options must be a keyword list, got: #{inspect(opts)}")

    {type, opts} = Keyword.pop(opts, :type, :f64)

    if type not in [:i64, :u64, :f64],
      do: raise(ArgumentError, ":type must be :i64, :u64 or :f64, got: #{inspect(type)}")

    column!("the column", values)
    column!("the indices", indices)
    Backend.gather!(Options.backend!(opts), values, indices)
  end

  @doc """
  The packed indices of rows that are selected for several columns together.

  See `Downsampler.multivariate_indices/4` for how they are selected and for the options. These are
  different for binaries:

    * `:x_type` - `:i64`, the default, or `:f64`
    * `:validity` - a list with a binary or `nil` for each column. A row that is missing in one column
      is not selected.

  An example:

      iex> f64 = fn values -> for v <- values, into: <<>>, do: <<v::float-little-64>> end
      iex> x = for t <- 0..6, into: <<>>, do: <<t::little-signed-64>>
      iex> cpu = f64.([10.0, 95.0, 12.0, 14.0, 11.0, 13.0, 10.0])
      iex> memory = f64.([40.0, 42.0, 44.0, 90.0, 43.0, 42.0, 41.0])
      iex> indices = Downsampler.Binary.multivariate_indices(x, [cpu, memory], 4)
      iex> Downsampler.Binary.to_list(indices)
      [0, 1, 3, 6]
  """
  @spec multivariate_indices(binary(), [binary()], pos_integer(), keyword()) :: binary()
  def multivariate_indices(x, columns, target, opts \\ []),
    do: x |> many(columns, target, opts, false) |> elem(0)

  @doc "Like `multivariate_indices/4`, with the offsets of `segments/3`."
  @spec multivariate_segments(binary(), [binary()], pos_integer(), keyword()) ::
          {binary(), binary()}
  def multivariate_segments(x, columns, target, opts \\ []),
    do: many(x, columns, target, opts, false)

  @doc """
  Like `multivariate_segments/4`, with the values of the selected rows instead of their indices.

  Returns `{x, columns, offsets}`, where `columns` has one binary for each that was given.
  """
  @spec multivariate_downsample(binary(), [binary()], pos_integer(), keyword()) ::
          {binary(), [binary()], binary()}
  def multivariate_downsample(x, columns, target, opts \\ []),
    do: many(x, columns, target, opts, true)

  defp many(x, columns, target, opts, gather?) do
    opts = y_type!(opts)
    {x_type, opts} = x_type!(opts)
    Multivariate.columns!(columns)
    column!("x", x)

    for {column, at} <- Enum.with_index(columns) do
      column!("column #{at}", column)

      if byte_size(column) != byte_size(x) do
        raise ArgumentError,
              "x and column #{at} must have the same length, " <>
                "got: #{byte_size(x)} and #{byte_size(column)} bytes"
      end
    end

    {validity, opts} = Keyword.pop(opts, :validity)
    validities = validities!(validity, length(columns), rows(x))
    Multivariate.packed(x, x_type, columns, validities, target, opts, gather?)
  end

  defp validities!(nil, _, _), do: []

  defp validities!(masks, columns, rows) do
    if not (is_list(masks) and List.improper?(masks) == false and length(masks) == columns) do
      raise ArgumentError,
            ":validity must be a list with a binary or nil for each of #{columns} columns"
    end

    Enum.map(masks, &validity!(&1, rows))
  end

  @doc """
  The least target that `gap_policy: :strict` accepts, see `Downsampler.minimum_target/2`.

  Takes `y` and options, or `x`, `y` and options.
  """
  @spec minimum_target(binary(), keyword()) :: pos_integer()
  def minimum_target(y, opts), do: minimum(input!(y, opts))

  @doc "`minimum_target/2` with x."
  @spec minimum_target(binary(), binary(), keyword()) :: pos_integer()
  def minimum_target(x, y, opts), do: minimum(input!(x, y, opts))

  defp minimum({x, x_type, y, validity, opts}) do
    {config, backend} = Options.build!(4, x_type, Options.strict!(opts))
    Backend.minimum_target!(backend, x, y, validity, config)
  end

  @doc "Unpacks indices or offsets."
  @spec to_list(binary()) :: [non_neg_integer()]
  def to_list(packed) when is_binary(packed) and rem(byte_size(packed), 8) == 0,
    do: for(<<index::little-64 <- packed>>, do: index)

  def to_list(other),
    do: raise(ArgumentError, "expected packed 64-bit integers, got: #{inspect(other)}")

  defp select(y, target, opts), do: y |> input!(opts) |> run(target)
  defp select(x, y, target, opts), do: x |> input!(y, opts) |> run(target)

  defp run({x, x_type, y, validity, opts}, target) do
    {config, backend} = Options.build!(target, x_type, opts)
    Backend.select!(backend, x, y, validity, target, config)
  end

  # The checked columns, and the options that are left.
  defp input!(y, opts) do
    opts = y_type!(opts)

    if Keyword.has_key?(opts, :x_type),
      do: raise(ArgumentError, ":x_type needs a binary with x")

    column!("y", y)
    {validity, opts} = Keyword.pop(opts, :validity)
    {<<>>, :index, y, validity!(validity, rows(y)), opts}
  end

  defp input!(x, y, opts) do
    opts = y_type!(opts)
    {x_type, opts} = x_type!(opts)
    column!("x", x)
    column!("y", y)

    if byte_size(x) != byte_size(y) do
      raise ArgumentError,
            "x and y must have the same length, got: #{byte_size(x)} and #{byte_size(y)} bytes"
    end

    {validity, opts} = Keyword.pop(opts, :validity)
    {x, x_type, y, validity!(validity, rows(y)), opts}
  end

  defp rows(column), do: div(byte_size(column), 8)

  defp x_type!(opts) do
    {x_type, opts} = Keyword.pop(opts, :x_type, :i64)

    if x_type not in [:i64, :f64],
      do: raise(ArgumentError, ":x_type must be :i64 or :f64, got: #{inspect(x_type)}")

    {x_type, opts}
  end

  defp y_type!(opts) do
    if not Keyword.keyword?(opts),
      do: raise(ArgumentError, "options must be a keyword list, got: #{inspect(opts)}")

    {y_type, opts} = Keyword.pop(opts, :y_type, :f64)

    if y_type != :f64,
      do: raise(ArgumentError, ":y_type must be :f64, got: #{inspect(y_type)}")

    opts
  end

  defp column!(name, column) do
    if not is_binary(column), do: raise(ArgumentError, "#{name} must be a binary")

    if rem(byte_size(column), 8) != 0 do
      raise ArgumentError,
            "the size of #{name} must be a multiple of 8 bytes, got: #{byte_size(column)}"
    end
  end

  defp validity!(nil, _), do: <<>>

  defp validity!(validity, rows) do
    if not (is_binary(validity) and byte_size(validity) == rows),
      do:
        raise(ArgumentError, ":validity must be a binary with one byte for each of #{rows} rows")

    validity
  end
end
