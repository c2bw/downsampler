defmodule Downsampler do
  @moduledoc """
  Reduces time series to representative points for charts.

      iex> points = [{1, 10.0}, {2, 15.0}, {3, 12.0}, {4, 90.0}, {5, 14.0}]
      iex> Downsampler.lttb(points, 3)
      [{1, 10.0}, {4, 90.0}, {5, 14.0}]

  Every algorithm selects rows of the original data. No point is made up, moved or averaged.

  | Function | Selects | Number of points |
  | --- | --- | --- |
  | `lttb/3` | the row with the largest triangle in each bucket | the target |
  | `minmax_lttb/3` | the same among preselected extremes, much faster on large data | the target |
  | `minmax/3` | minimum and maximum of each bucket | at most the target |
  | `m4/3` | first, minimum, maximum and last of each bucket | at most the target |
  | `every_nth/3` | rows at equal steps | the target |

  The [guide](choosing_an_algorithm.html) says when to use which. For numbers that are in memory
  as binaries already, see `Downsampler.Binary`.

  ## Data

  Each function takes one of these shapes:

    * points, `lttb([{x, y}, ...], target)`, and returns points
    * plain values, `lttb([y, ...], target)`, whose x is their index. The result has pairs of
      `{index, y}`
    * two columns, `lttb(xs, ys, target)`, and returns `{xs, ys}`
    * maps with `:x` and `:y`, and returns those maps
    * rows of any shape, with functions that take x and y from a row, and returns those rows:

          iex> rows = [%{at: 1, load: 0.4}, %{at: 2, load: 7.5}, %{at: 3, load: 0.3}]
          iex> Downsampler.lttb(rows, 2, x: & &1.at, y: & &1.load)
          [%{at: 1, load: 0.4}, %{at: 3, load: 0.3}]

  Numbers are integers or floats. The returned terms are the ones that you gave.

  x must not decrease. Equal x are fine and keep their order. Nothing is sorted for you.

  A y of `nil` is a missing measurement. It is never selected, and the series has a gap there.
  NaN and infinity do not exist in Elixir's floats; in binaries they are refused.

  ## Gaps

  A chart should not draw a line across an outage. `segments/3` returns the selected rows in one
  list for each stretch without a gap:

      iex> Downsampler.segments([1, 5, 2, nil, 7, 3, 9], 5, algorithm: :lttb)
      [[0, 1, 2], [4, 6]]

  With `:max_gap`, a jump in x is a gap as well. The target is a limit for all stretches together.
  Each gets the least that its algorithm needs, and the rest goes by their number of rows. If
  gaps would cost more than half of the target, the shortest are bridged.

  `gap_policy: :strict` never bridges one. Every stretch is then in the result, and a target that is
  too small for that raises with the one that is needed, which `minimum_target/2` returns as well.

  Only `segments/3` tells where the gaps are. The other functions return the same rows in one list.

  ## Options

    * `:x` and `:y` - functions that take a row and return its x and its y, for a list of rows of any
      shape. Without `:x`, x is the index of the row.
    * `:max_gap` - a larger difference between neighbouring x is a gap. `nil`, the default, turns
      this off.
    * `:gap_policy` - `:adaptive`, the default, bridges short gaps if there are many, and `:strict`
      none. See [gaps](#module-gaps).
    * `:backend` - `:auto`, the default, takes the native backend in Blood if it was compiled in
      and pure Elixir otherwise. `:blood` and `:elixir` insist on one. Both select the same rows.
    * `:bucket_by` - for `minmax`, `m4` and `minmax_lttb`: `:x` for buckets of equal width, the
      default, or `:count` for buckets of equally many rows.
    * `:x_range` - for `minmax` and `m4`: `{from, to}` lays the buckets over this range, such as
      the x axis of a chart, instead of the range of the data. Rows outside are not selected. Gaps
      then only group the rows and do not change which are selected. With `gap_policy: :strict` they
      cut the buckets that they are in, and there is one bucket less for each. `nil`, the default,
      is off.
    * `:preselection_ratio` - for `minmax_lttb`: how many extremes to preselect for each point of
      the target, 4 by default.
    * `:algorithm` - for `downsample/3`, `indices/3` and `segments/3`: `:minmax_lttb`, the default,
      `:lttb`, `:minmax`, `:m4` or `:every_nth`.

  ## Errors

  Wrong arguments and data that breaks a rule raise `ArgumentError`, with the row if there is one.
  So does a target below the minimum: 4 for `m4`, 1 for `every_nth` and 2 for the others. A target
  above the number of rows returns all rows that are not missing.
  """

  alias Downsampler.{Backend, Binary, Input, Lazy, Multivariate, Options}

  @typedoc "Points, values whose x is their index, or rows of any shape with the options for them."
  @type data ::
          [{number(), number() | nil}]
          | [number() | nil]
          | [%{x: number(), y: number() | nil}]
          | [term()]

  @typedoc "The selected rows, `{index, value}` for values and `{xs, ys}` for columns."
  @type result :: [term()] | {[number()], [number()]}

  @algorithms [
    lttb: """
    Largest triangle three buckets.

    Keeps the first and the last row. From each bucket between them, takes the row that forms the
    largest triangle with the row selected before it and the average of the next bucket. Returns
    exactly `target` rows, if there are as many.

    By Sveinn Steinarsson, *Downsampling Time Series for Visual Representation*, 2013.

        iex> Downsampler.lttb([{1, 10}, {2, 15}, {3, 12}, {4, 90}, {5, 14}], 3)
        [{1, 10}, {4, 90}, {5, 14}]
        iex> Downsampler.lttb([1, 2, 3, 4, 5], [10, 15, 12, 90, 14], 3)
        {[1, 4, 5], [10, 90, 14]}
        iex> Downsampler.lttb([10, 15, 12, 90, 14], 3)
        [{0, 10}, {3, 90}, {4, 14}]
    """,
    minmax: """
    The first minimum and the first maximum of each of `div(target, 2)` buckets.

    Keeps every extreme of a bucket, but not always the first and the last row. Returns fewer rows
    than the target if a bucket is empty or has equal values only.

        iex> Downsampler.minmax([0, 5, 1, 9, 2, 2, 7, 0], 4)
        [{0, 0}, {3, 9}, {6, 7}, {7, 0}]
    """,
    minmax_lttb: """
    Preselects minima and maxima, then runs LTTB on those.

    Looks much like `lttb/3` and takes a fraction of its time on large data. Preselects
    `:preselection_ratio` rows for each point of the target. With fewer rows than that, or if too
    few are left, this is `lttb/3`. Returns exactly `target` rows, if there are as many.

    By Jeroen and Jonas Van Der Donckt and others, *MinMaxLTTB*, 2023, arXiv:2305.00332.

        iex> values = for i <- 0..999, do: if(i == 500, do: 100, else: rem(i, 7))
        iex> selected = Downsampler.minmax_lttb(values, 50)
        iex> {length(selected), {500, 100} in selected}
        {50, true}
    """,
    m4: """
    First, minimum, maximum and last row of each of `div(target, 4)` buckets.

    With one bucket for each pixel column of a line chart, the picture is that of all the data. Use
    `:x_range` to put the buckets where the pixels are. Returns fewer rows than the target if a
    bucket is empty or a row has two roles.

    By Uwe Jugel and others, *M4: A Visualization-Oriented Time Series Data Aggregation*, 2014.

        iex> Downsampler.m4([5, 9, 1, 9, 4, 6], 4)
        [{0, 5}, {1, 9}, {2, 1}, {5, 6}]
    """,
    every_nth: """
    Rows at equal steps, starting with the first.

    Knows nothing about the values and misses spikes. It is here to compare with. Returns exactly
    `target` rows, if there are as many.

        iex> Downsampler.every_nth([0, 5, 1, 9, 2, 2], 3)
        [{0, 0}, {2, 1}, {4, 2}]
    """
  ]

  for {name, doc} <- @algorithms do
    @doc doc <> "\nSee the [options](#module-options). For columns, give `xs, ys, target`.\n"
    @spec unquote(name)(data(), pos_integer(), keyword()) :: result()
    @spec unquote(name)([number()], [number() | nil], pos_integer()) :: result()
    def unquote(name)(data, target, opts \\ [])

    def unquote(name)(xs, ys, target) when is_list(ys),
      do: columns(xs, ys, target, only(unquote(name), []))

    def unquote(name)(data, target, opts), do: rows(data, target, only(unquote(name), opts))

    @doc "`#{name}/3` for two columns with options."
    @spec unquote(name)([number()], [number() | nil], pos_integer(), keyword()) ::
            {[number()], [number()]}
    def unquote(name)(xs, ys, target, opts),
      do: columns(xs, ys, target, only(unquote(name), opts))
  end

  @doc """
  Runs the algorithm that the option `:algorithm` names, by default `:minmax_lttb`.

      iex> Downsampler.downsample([{1, 10}, {2, 15}, {3, 90}, {4, 14}], 3, algorithm: :lttb)
      [{1, 10}, {3, 90}, {4, 14}]
  """
  @spec downsample(data(), pos_integer(), keyword()) :: result()
  @spec downsample([number()], [number() | nil], pos_integer()) :: result()
  def downsample(data, target, opts \\ [])
  def downsample(xs, ys, target) when is_list(ys), do: columns(xs, ys, target, [])
  def downsample(data, target, opts), do: rows(data, target, opts)

  @doc "`downsample/3` for two columns with options."
  @spec downsample([number()], [number() | nil], pos_integer(), keyword()) ::
          {[number()], [number()]}
  def downsample(xs, ys, target, opts), do: columns(xs, ys, target, opts)

  @doc """
  The indices of the selected rows, from 0, each once and in order.

  Use them to look up other columns, metadata or the original timestamps.

      iex> Downsampler.indices([10, 15, 12, 90, 14], 3, algorithm: :lttb)
      [0, 3, 4]
      iex> Downsampler.indices([1, 2, 3, 4, 5], [10, 15, 12, 90, 14], 3)
      [0, 3, 4]
  """
  @spec indices(data(), pos_integer(), keyword()) :: [non_neg_integer()]
  @spec indices([number()], [number() | nil], pos_integer()) :: [non_neg_integer()]
  def indices(data, target, opts \\ [])
  def indices(xs, ys, target) when is_list(ys), do: indices(xs, ys, target, [])

  def indices(data, target, opts) do
    {packed, opts} = pack_rows!(data, opts)
    {indices, _} = select(packed, target, opts)
    Binary.to_list(indices)
  end

  @doc "`indices/3` for two columns with options."
  @spec indices([number()], [number() | nil], pos_integer(), keyword()) :: [non_neg_integer()]
  def indices(xs, ys, target, opts) do
    {indices, _} = xs |> pack!(ys) |> select(target, opts)
    Binary.to_list(indices)
  end

  @doc """
  Like `indices/3`, with one list for each stretch without a gap. See [gaps](#module-gaps).

      iex> cpu = [{0, 10}, {10, 12}, {20, 11}, {500, 40}, {510, 42}]
      iex> Downsampler.segments(cpu, 10, max_gap: 60)
      [[0, 1, 2], [3, 4]]
  """
  @spec segments(data(), pos_integer(), keyword()) :: [[non_neg_integer()]]
  @spec segments([number()], [number() | nil], pos_integer()) :: [[non_neg_integer()]]
  def segments(data, target, opts \\ [])
  def segments(xs, ys, target) when is_list(ys), do: segments(xs, ys, target, [])

  def segments(data, target, opts) do
    {packed, opts} = pack_rows!(data, opts)
    packed |> select(target, opts) |> split()
  end

  @doc "`segments/3` for two columns with options."
  @spec segments([number()], [number() | nil], pos_integer(), keyword()) :: [[non_neg_integer()]]
  def segments(xs, ys, target, opts), do: xs |> pack!(ys) |> select(target, opts) |> split()

  @doc """
  The indices of rows that are selected for several columns together.

  Takes x and a list of columns, which all have a value for each x. The result is one list of rows, so
  charts of all columns have their points at the same x.

      iex> cpu = [10, 95, 12, 14, 11, 13, 10]
      iex> memory = [40, 42, 44, 90, 43, 42, 41]
      iex> Downsampler.multivariate_indices([0, 1, 2, 3, 4, 5, 6], [cpu, memory], 4)
      [0, 1, 3, 6]

  This is LTTB with another score. Each row of a bucket forms a triangle in each column, with the row
  selected before it and the average of the next bucket. The areas of a row are made comparable and
  become one number, and the row with the largest is selected. It is a heuristic of this library and
  no published algorithm. See the [guide](multivariate.html).

  With one column, the result is that of `lttb/3`. A row that is `nil` in one column is missing for all
  of them, and a gap.

  ## Options

    * `:normalize` - `:min_max`, the default, divides the areas of a column by the difference between
      its largest and smallest value, in each stretch without a gap. `:none` compares them as
      they are, for columns with the same unit.
    * `:score` - `:max`, the default, takes the largest area of a row, and `:sum` adds them up.
    * `:weights` - a number from 0 for each column that its areas are multiplied by, 1 by default.
      Only the proportions count. A column with 0 has no say in the selection.
    * `:max_gap`, `:gap_policy` and `:backend` as in the [options](#module-options)

  A column whose values are all equal has no say either.
  """
  @spec multivariate_indices([number()], [[number() | nil]], pos_integer(), keyword()) ::
          [non_neg_integer()]
  def multivariate_indices(xs, columns, target, opts \\ []) do
    {indices, _} = Multivariate.lists(xs, columns, target, opts)
    Binary.to_list(indices)
  end

  @doc """
  Like `multivariate_indices/4`, with one list for each stretch without a gap.

      iex> cpu = [10, 12, 11, 40, 42]
      iex> memory = [50, 51, 52, 90, 91]
      iex> Downsampler.multivariate_segments([0, 10, 20, 500, 510], [cpu, memory], 5, max_gap: 60)
      [[0, 1, 2], [3, 4]]
  """
  @spec multivariate_segments([number()], [[number() | nil]], pos_integer(), keyword()) ::
          [[non_neg_integer()]]
  def multivariate_segments(xs, columns, target, opts \\ []),
    do: xs |> Multivariate.lists(columns, target, opts) |> split()

  @doc """
  The least target that `gap_policy: :strict` accepts for this data.

  That is what the algorithm needs for each stretch without a gap, and never less than its own
  minimum. Takes the options of `segments/3`.

      iex> cpu = [{0, 10}, {10, 12}, {20, 11}, {500, 40}, {510, 42}]
      iex> Downsampler.minimum_target(cpu, algorithm: :lttb, max_gap: 60)
      4
  """
  @spec minimum_target(data(), keyword()) :: pos_integer()
  def minimum_target(data, opts \\ []) do
    {packed, opts} = pack_rows!(data, opts)
    minimum(packed, opts)
  end

  @doc "`minimum_target/2` for two columns."
  @spec minimum_target([number()], [number() | nil], keyword()) :: pos_integer()
  def minimum_target(xs, ys, opts), do: xs |> pack!(ys) |> minimum(opts)

  defp minimum(packed, opts) do
    opts = Options.strict!(opts)
    # Any target will do here, and 4 is enough for all algorithms.
    {config, backend} = Options.build!(4, x_type(packed), opts)
    Backend.minimum_target!(backend, packed.x, packed.y, packed.validity, config)
  end

  @doc """
  LTTB for a stream, also one without an end.

  Takes a bucket size instead of a target, as the number of rows is not known: one row is selected
  from each `bucket_size` rows. That is a number from 1, such as 20 or 2.5. The first and the last
  row are selected as well.

      iex> 1..1_000_000 |> Downsampler.stream(100) |> Enum.take(3)
      [{0, 1}, {1, 2}, {101, 102}]

  Takes any enumerable of the shapes that `lttb/3` takes in a list, and returns a lazy stream of the
  selected rows. It holds the rows of about two buckets, and a row is returned once the bucket after
  it is full. If the rows between the first and the last fill all buckets, the result is that of
  `lttb/3`.

  A `nil` as y, or a jump in x beyond `:max_gap`, is a gap. The last row before it and the first
  after it are selected, and the buckets start anew.

  A gap is never bridged, so there is no `:gap_policy`.

  Always runs in Elixir. Wrong data raises when the stream gets there.

  ## Options

    * `:x`, `:y` and `:max_gap` as in the [options](#module-options)
  """
  @spec stream(Enumerable.t(), number(), keyword()) :: Enumerable.t()
  def stream(rows, bucket_size, opts \\ []) do
    {max_gap, x, y} = Options.stream!(bucket_size, opts)
    Lazy.stream(rows, bucket_size, max_gap, &Input.reader(&1, x, y))
  end

  @doc """
  Whether the native backend was compiled in, so that `backend: :auto` uses it.
  """
  @spec native_available?() :: boolean()
  def native_available?, do: Backend.native?()

  defp rows(data, target, opts) do
    {packed, opts} = pack_rows!(data, opts)
    {indices, _} = select(packed, target, opts)
    Input.pick(packed.shape, data, Binary.to_list(indices))
  end

  defp columns(xs, ys, target, opts) do
    {indices, _} = xs |> pack!(ys) |> select(target, opts)
    Input.pick(:columns, {xs, ys}, Binary.to_list(indices))
  end

  defp only(algorithm, opts) do
    if is_list(opts) and List.keymember?(opts, :algorithm, 0) do
      raise ArgumentError, "#{algorithm} takes no :algorithm. Use downsample to choose one"
    end

    if is_list(opts), do: [{:algorithm, algorithm} | opts], else: opts
  end

  defp pack_rows!(data, opts) do
    if not proper?(data) do
      raise ArgumentError, "expected a list of points or numbers, got: #{inspect(data)}"
    end

    {x, y, opts} = Options.functions!(opts)
    {if(y, do: Input.pack!(data, x, y), else: Input.pack!(data)), opts}
  end

  defp pack!(xs, ys) do
    if not (proper?(xs) and proper?(ys)) do
      raise ArgumentError, "expected a list of x and a list of y"
    end

    Input.pack!(xs, ys)
  end

  defp proper?(list), do: is_list(list) and List.improper?(list) == false

  defp select(packed, target, opts) do
    {config, backend} = Options.build!(target, x_type(packed), opts)
    Backend.select!(backend, packed.x, packed.y, packed.validity, target, config)
  end

  # Without rows nothing tells the type of x, so options with integers and floats are both right.
  defp x_type(%{y: <<>>}), do: :f64
  defp x_type(packed), do: packed.x_type

  defp split({indices, offsets}) do
    [_ | ends] = Binary.to_list(offsets)

    {segments, _} =
      Enum.map_reduce(ends, {Binary.to_list(indices), 0}, fn stop, {rows, start} ->
        {segment, rows} = Enum.split(rows, stop - start)
        {segment, {rows, stop}}
      end)

    segments
  end
end
