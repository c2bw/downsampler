defmodule Downsampler.Data do
  @moduledoc false
  use ExUnitProperties
  # Fixed series that the tests share.

  def w, do: [0.0, 5.0, 1.0, 9.0, 2.0, 2.0, 7.0, 0.0, 3.0, 8.0, 1.0, 4.0]

  def irregular, do: [0, 1, 2, 3, 4, 5, 60, 61, 62, 80, 99, 100]

  def saw, do: for(i <- 0..199, do: rem(i * 7919, 101) * 1.0)

  # Generators. They make packed columns, as the backends take them.

  @algorithms [:lttb, :minmax, :minmax_lttb, :m4, :every_nth]
  def algorithms, do: @algorithms

  @doc "The number of runs of a property. DOWNSAMPLER_RUNS multiplies it, for a thorough search."
  def runs(count), do: count * String.to_integer(System.get_env("DOWNSAMPLER_RUNS", "1"))

  @doc "Everything that a backend is called with, for one algorithm."
  def call(algorithm, policies \\ [:adaptive]) do
    gen all rows <- frequency([{1, integer(0..5)}, {4, integer(6..60)}, {2, integer(61..400)}]),
            {x_type, xs} <- x(rows),
            ys <- y(rows),
            validity <- validity(rows),
            target <- target(rows, Downsampler.Options.minimum(algorithm)),
            policy <- member_of(policies),
            opts <- opts(algorithm, x_type, xs) do
      opts = [algorithm: algorithm, gap_policy: policy] ++ opts
      {config, _} = Downsampler.Options.build!(target, x_type, opts)

      %{
        x: pack_x(x_type, xs),
        xs: if(x_type == :index, do: Enum.to_list(0..(rows - 1)//1), else: xs),
        y: for(v <- ys, into: <<>>, do: <<v::float-little-64>>),
        ys: ys,
        validity: validity,
        target: target,
        config: config
      }
    end
  end

  @doc "Everything that a selection for several columns is called with."
  def many(columns \\ frequency([{9, integer(1..6)}, {1, integer(31..40)}])) do
    gen all rows <- frequency([{1, integer(0..5)}, {6, integer(6..60)}, {1, integer(61..300)}]),
            count <- columns,
            {x_type, xs} <-
              one_of([map(integers(rows), &{:i64, &1}), map(floats(rows), &{:f64, &1})]),
            ys <- list_of(y(rows), length: count),
            masks <- list_of(validity(rows), length: count),
            masked <- integer(0..2),
            target <- target(rows, 2),
            policy <- member_of([:adaptive, :strict]),
            gap <- one_of([constant([]), map(integer(1..50), &[max_gap: &1])]),
            normalize <- member_of([:min_max, :none]),
            score <- member_of([:max, :sum]),
            weights <- list_of(member_of([0, 1, 1.0, 0.25, 3, 1.0e300, 1.0e-300]), length: count) do
      weights = if Enum.all?(weights, &(&1 == 0)), do: nil, else: weights

      %{
        x: pack_x(x_type, xs),
        x_type: x_type,
        xs: xs,
        columns: for(y <- ys, do: pack_x(:f64, y)),
        # Few columns with missing rows, or hardly any row would be left.
        validity:
          for(
            {mask, at} <- Enum.with_index(masks),
            do: if(at < masked and mask != <<>>, do: mask)
          ),
        rows: rows,
        target: target,
        opts: [gap_policy: policy, normalize: normalize, score: score, weights: weights] ++ gap
      }
    end
  end

  defp pack_x(:index, _), do: <<>>
  defp pack_x(:i64, xs), do: for(x <- xs, into: <<>>, do: <<x::little-signed-64>>)
  defp pack_x(:f64, xs), do: for(x <- xs, into: <<>>, do: <<x::float-little-64>>)

  defp target(rows, minimum) do
    frequency([
      {4, integer(minimum..max(minimum, div(rows, 3)))},
      {2, integer(minimum..max(minimum, rows + 3))}
    ])
  end

  defp x(rows) do
    one_of([
      constant({:index, nil}),
      map(integers(rows), &{:i64, &1}),
      map(floats(rows), &{:f64, &1})
    ])
  end

  defp integers(rows) do
    base =
      member_of([0, -500, 1_700_000_000_000, 1_700_000_000_000_000_000, -(2 ** 63), 2 ** 62])

    step =
      member_of([
        integer(0..3),
        integer(1..1_000_000),
        frequency([{9, integer(0..5)}, {1, integer(0..100_000)}]),
        constant(0),
        # Up to the width of i64 together.
        integer(0..div(2 ** 62, max(rows, 1)))
      ])

    gen all base <- base, step <- step, steps <- list_of(step, length: rows) do
      Enum.scan(steps, base, &+/2)
    end
  end

  defp floats(rows) do
    one_of([
      map(integers(rows), fn xs -> Enum.map(xs, &(&1 / 7)) end),
      map(list_of(any_float(), length: rows), &Enum.sort/1),
      map(list_of(huge(), length: rows), &Enum.sort/1)
    ])
  end

  # The generators of StreamData for floats take very long. These start from integers.
  defp unit, do: map(integer(-(2 ** 53)..(2 ** 53)), &(&1 / 2 ** 53))
  defp huge, do: map(unit(), &(&1 * 1.7e308))

  # Any bits that are a finite number.
  defp any_float do
    map({integer(0..1), integer(0..2046), integer(0..(2 ** 52 - 1))}, fn {sign, exponent, rest} ->
      <<float::float>> = <<sign::1, exponent::11, rest::52>>
      float
    end)
  end

  defp y(rows) do
    value =
      member_of([
        map(integer(-3..3), &(&1 / 1)),
        map(unit(), &(&1 * 1000)),
        any_float(),
        huge(),
        one_of([huge(), map(integer(-3..3), &(&1 / 1))]),
        map(integer(-50..50), &(&1 * 5.0e-324)),
        member_of([0.0, -0.0]),
        constant(1.5)
      ])

    bind(value, &list_of(&1, length: rows))
  end

  # One byte for each row, or nothing.
  defp validity(rows) do
    byte =
      member_of([
        member_of([0, 1]),
        frequency([{20, constant(1)}, {1, constant(0)}]),
        frequency([{1, integer(1..255)}, {9, constant(0)}])
      ])

    one_of([
      constant(<<>>),
      map(bind(byte, &list_of(&1, length: rows)), &:erlang.list_to_binary/1)
    ])
  end

  defp opts(algorithm, x_type, xs) do
    limit =
      if x_type == :f64, do: map(integer(1..100_000_000), &(&1 / 1000)), else: integer(1..50)

    max_gap = one_of([constant([]), map(limit, &[max_gap: &1])])

    specific =
      case algorithm do
        a when a in [:minmax, :m4] ->
          one_of([constant([]), constant(bucket_by: :count), x_range(x_type, xs)])

        :minmax_lttb ->
          gen all by <- member_of([:x, :count]), ratio <- integer(2..6) do
            [bucket_by: by, preselection_ratio: ratio]
          end

        _ ->
          constant([])
      end

    map({max_gap, specific}, fn {a, b} -> a ++ b end)
  end

  defp x_range(_, []), do: constant([])

  defp x_range(x_type, xs) do
    xs = xs || Enum.to_list(-20..450)
    first = Enum.min(xs)
    last = Enum.max(xs)

    value =
      if x_type == :f64,
        do: member_of(xs),
        else: one_of([member_of(xs), integer(first..last), constant(first), constant(last)])

    map({value, value}, fn {a, b} -> [x_range: {min(a, b), max(a, b)}] end)
  end
end
