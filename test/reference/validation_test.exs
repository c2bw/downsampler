defmodule Downsampler.ValidationTest do
  use ExUnit.Case, async: true

  import Downsampler.Case

  @nan <<0, 0, 0, 0, 0, 0, 0xF8, 0x7F>>
  @infinity <<0, 0, 0, 0, 0, 0, 0xF0, 0x7F>>
  @negative_infinity <<0, 0, 0, 0, 0, 0, 0xF0, 0xFF>>

  defp f(numbers),
    do: for(n <- numbers, into: <<>>, do: if(is_binary(n), do: n, else: <<n::float-little-64>>))

  defp i(numbers), do: for(n <- numbers, into: <<>>, do: <<n::little-signed-64>>)

  defp check(backend, x_type, x, y, validity \\ <<>>) do
    {config, _} = Downsampler.Options.build!(9, x_type, algorithm: :every_nth)
    select(backend, x, y, validity, 9, config)
  end

  for backend <- backends() do
    describe "#{backend}" do
      @backend backend

      test "x must not decrease" do
        assert check(@backend, :i64, i([1, 3, 2]), f([1, 1, 1])) == {:error, {:x_unsorted, 2}}
        assert check(@backend, :f64, f([1, 3, 2]), f([1, 1, 1])) == {:error, {:x_unsorted, 2}}

        assert check(@backend, :i64, i([-1, 0, -1, -2]), f([1, 1, 1, 1])) ==
                 {:error, {:x_unsorted, 2}}
      end

      test "equal x are fine" do
        assert check(@backend, :i64, i([1, 1, 1]), f([1, 2, 3])) == [[0, 1, 2]]
        assert check(@backend, :f64, f([0.0, -0.0, 0.0]), f([1, 2, 3])) == [[0, 1, 2]]
      end

      test "y must be finite" do
        for bad <- [@nan, @infinity, @negative_infinity] do
          assert check(@backend, :index, <<>>, f([1, bad, bad])) == {:error, {:y_not_finite, 1}}
          assert check(@backend, :index, <<>>, f([1, bad, 2]), <<1, 0, 1>>) == [[0], [2]]
        end
      end

      test "a bad y is found after a missing row" do
        assert check(@backend, :index, <<>>, f([1, @nan, @nan]), <<1, 0, 1>>) ==
                 {:error, {:y_not_finite, 2}}
      end

      test "x must be finite, even in a missing row" do
        for bad <- [@nan, @infinity, @negative_infinity] do
          assert check(@backend, :f64, f([1, bad]), f([1, 2]), <<1, 0>>) ==
                   {:error, {:x_not_finite, 1}}
        end
      end

      test "a bad x is found at each place of a longer column" do
        xs = Enum.to_list(1..15)

        for at <- 1..14, bad <- [@nan, @infinity, @negative_infinity] do
          x = f(List.replace_at(xs, at, bad))
          assert check(@backend, :f64, x, f(xs)) == {:error, {:x_not_finite, at}}

          assert check(@backend, :f64, f(List.replace_at(xs, at, -5)), f(xs)) ==
                   {:error, {:x_unsorted, at}}
        end
      end

      test "the difference of the outer x must fit" do
        x = i([-(2 ** 63), 2 ** 63 - 1])
        assert check(@backend, :i64, x, f([1, 2])) == {:error, :x_too_wide}
        assert check(@backend, :i64, i([-1, 2 ** 63 - 1]), f([1, 2])) == {:error, :x_too_wide}
        assert check(@backend, :i64, i([0, 2 ** 63 - 1]), f([1, 2])) == [[0, 1]]
      end

      test "x is checked before y" do
        assert check(@backend, :i64, i([1, 3, 2]), f([@nan, 1, 1])) == {:error, {:x_unsorted, 2}}
      end

      test "any validity byte but zero means present" do
        assert check(@backend, :index, <<>>, f([1, 2, 3]), <<1, 255, 0>>) == [[0, 1]]
      end
    end
  end
end
