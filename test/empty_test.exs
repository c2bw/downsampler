defmodule Downsampler.EmptyTest do
  # An empty list does not tell whether its x would have been integers or floats.
  use ExUnit.Case, async: true

  import Downsampler.Case, only: [backends: 0]

  for backend <- backends(), {gap, range} <- [{0.5, {0.0, 60.0}}, {5, {0, 60}}] do
    test "#{backend}: no rows give an empty result with max_gap #{gap}" do
      for algorithm <- Downsampler.Data.algorithms() do
        opts = [max_gap: unquote(gap), backend: unquote(backend)]
        assert apply(Downsampler, algorithm, [[], 100, opts]) == []
        assert apply(Downsampler, algorithm, [[], [], 100, opts]) == {[], []}
        opts = [algorithm: algorithm] ++ opts
        assert Downsampler.segments([], 100, opts) == []
        assert Downsampler.indices([], [], 100, opts) == []
      end

      for algorithm <- [:minmax, :m4] do
        opts = [x_range: unquote(Macro.escape(range)), backend: unquote(backend)]
        assert apply(Downsampler, algorithm, [[], 100, opts]) == []
        assert apply(Downsampler, algorithm, [[], [], 100, opts]) == {[], []}
      end
    end
  end

  test "wrong options still raise" do
    assert_raise ArgumentError, ~r/:max_gap must be a positive number/, fn ->
      Downsampler.segments([], 100, max_gap: -1)
    end
  end
end
