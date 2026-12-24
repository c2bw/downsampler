defmodule Downsampler.Algorithms.ExtremesTest do
  # The Blood backend looks for extremes eight rows at a time. The first of equal rows must still
  # win, wherever it is.
  use ExUnit.Case, async: true

  import Downsampler.Case, only: [backends: 0]

  for backend <- backends() do
    test "#{backend}: the first of two equal extremes, at any two places of 1 to 17 rows" do
      for rows <- 1..17, first <- 0..(rows - 1), second <- first..(rows - 1), sign <- [1, -1] do
        ys = for row <- 0..(rows - 1), do: if(row in [first, second], do: sign * 5.0, else: 0.0)
        # One bucket. The other extreme is the first 0.0, if there is one.
        zero = Enum.find_index(ys, &(&1 == 0.0))
        expected = Enum.sort(Enum.uniq([first, zero || first]))

        # A target of 2 selects all of 1 or 2 rows.
        expected = if rows <= 2, do: Enum.to_list(0..(rows - 1)), else: expected
        assert indices(ys, unquote(backend)) == expected, "#{inspect(ys)}"
      end
    end

    test "#{backend}: 0.0 and -0.0 are equal" do
      for rows <- 3..17, odd <- 0..(rows - 1), {a, b} <- [{0.0, -0.0}, {-0.0, 0.0}] do
        ys = for row <- 0..(rows - 1), do: if(row == odd, do: a, else: b)
        assert indices(ys, unquote(backend)) == [0]
      end
    end
  end

  defp indices(ys, backend), do: Downsampler.indices(ys, 2, algorithm: :minmax, backend: backend)
end
