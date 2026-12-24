defmodule Downsampler.OptionsTest do
  use ExUnit.Case, async: true

  alias Downsampler.{Config, Options}

  describe "defaults" do
    test "without options" do
      assert Options.build!(10, :i64, []) ==
               {%Config{
                  algorithm: :minmax_lttb,
                  x_type: :i64,
                  bucket_by: :x,
                  ratio: 4,
                  max_gap: nil,
                  gap_policy: :adaptive,
                  x_range: nil
                }, :auto}
    end

    test "the minimum of each algorithm" do
      assert for(a <- [:every_nth, :lttb, :minmax, :minmax_lttb, :m4], do: Options.minimum(a)) ==
               [1, 2, 2, 2, 4]
    end
  end

  describe "accepted" do
    test "limits take the type of x" do
      assert {%{max_gap: {:f64, 5.0}}, _} = Options.build!(10, :f64, max_gap: 5)
      assert {%{max_gap: {:i64, 5}}, _} = Options.build!(10, :index, max_gap: 5)

      assert {%{x_range: {{:i64, -1}, {:i64, 7}}}, _} =
               Options.build!(10, :index, algorithm: :m4, x_range: {-1, 7})

      assert {%{x_range: {{:f64, 1.0}, {:f64, 1.5}}}, _} =
               Options.build!(10, :f64, algorithm: :minmax, x_range: {1, 1.5})
    end

    test "options of the algorithm" do
      assert {%{ratio: 2, bucket_by: :count}, :elixir} =
               Options.build!(2, :i64,
                 preselection_ratio: 2,
                 bucket_by: :count,
                 backend: :elixir
               )
    end
  end

  describe "refused" do
    for {name, target, type, opts, message} <- [
          {"a target below the minimum of lttb", 1, :i64, [algorithm: :lttb], ~r/at least 2/},
          {"a target below the minimum of m4", 3, :i64, [algorithm: :m4], ~r/at least 4/},
          {"a zero target", 0, :i64, [algorithm: :every_nth], ~r/at least 1/},
          {"a float target", 2.5, :i64, [], ~r/integer/},
          {"bucket_by with lttb", 9, :i64, [algorithm: :lttb, bucket_by: :count], ~r/bucket_by/},
          {"an unknown bucket_by", 9, :i64, [bucket_by: :time], ~r/bucket_by/},
          {"x_range with lttb", 9, :i64, [algorithm: :lttb, x_range: {0, 1}], ~r/x_range/},
          {"x_range with minmax_lttb", 9, :i64, [x_range: {0, 1}], ~r/x_range/},
          {"a backwards x_range", 9, :i64, [algorithm: :m4, x_range: {5, 1}], ~r/x_range/},
          {"an x_range that is no pair", 9, :i64, [algorithm: :m4, x_range: 5], ~r/x_range/},
          {"a too wide x_range", 9, :i64, [algorithm: :m4, x_range: {-(2 ** 63), 2 ** 63 - 1}],
           ~r/x_range/},
          {"an x_range beyond i64", 9, :i64, [algorithm: :m4, x_range: {0, 2 ** 63}],
           ~r/x_range/},
          {"a float x_range for integers", 9, :i64, [algorithm: :m4, x_range: {0, 1.5}],
           ~r/x_range/},
          {"a ratio of 1", 9, :i64, [preselection_ratio: 1], ~r/preselection_ratio/},
          {"a ratio with m4", 9, :i64, [algorithm: :m4, preselection_ratio: 4],
           ~r/preselection_ratio/},
          {"a zero gap", 9, :i64, [max_gap: 0], ~r/max_gap/},
          {"a float gap for integers", 9, :i64, [max_gap: 1.5], ~r/max_gap/},
          {"a gap that no float can hold", 9, :f64, [max_gap: 10 ** 400], ~r/max_gap/},
          {"an unknown option", 9, :i64, [foo: 1], ~r/foo/},
          {"options that are no keywords", 9, :i64, [1], ~r/keyword/},
          {"an unknown algorithm", 9, :i64, [algorithm: :nope], ~r/algorithm/},
          {"an unknown backend", 9, :i64, [backend: :rust], ~r/backend/}
        ] do
      test name do
        assert_raise ArgumentError, unquote(Macro.escape(message)), fn ->
          Options.build!(unquote(target), unquote(type), unquote(Macro.escape(opts)))
        end
      end
    end
  end

  test "nil turns max_gap and x_range off" do
    for x_type <- [:index, :i64, :f64] do
      opts = [algorithm: :minmax, max_gap: nil, x_range: nil]
      assert Options.build!(9, x_type, opts) == Options.build!(9, x_type, algorithm: :minmax)
    end

    points = [{1, 5}, {2, 9}, {50, 1}, {51, 3}]
    assert Downsampler.segments(points, 9, max_gap: nil) == [[0, 1, 2, 3]]
  end
end
