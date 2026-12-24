defmodule Downsampler.InputTest do
  use ExUnit.Case, async: true

  alias Downsampler.Input

  describe "packing" do
    test "integer x and mixed y" do
      p = Input.pack!([{1, 10}, {2, 1.5}])
      assert p.x == <<1::little-64, 2::little-64>>
      assert p.y == <<10.0::float-little-64, 1.5::float-little-64>>
      assert {p.x_type, p.validity, p.shape} == {:i64, <<>>, :points}
    end

    test "negative x" do
      assert Input.pack!([-5], [1]).x == <<-5::little-signed-64>>
    end

    test "one float makes all x floats" do
      p = Input.pack!([1, 2.5], [0, 0])
      assert {p.x_type, p.shape} == {:f64, :columns}
      assert p.x == <<1.0::float-little-64, 2.5::float-little-64>>
    end

    test "nil y is missing" do
      p = Input.pack!([1.0, nil, 2.0])
      assert p.validity == <<1, 0, 1>>
      assert p.y == <<1.0::float-little-64, 0.0::float-little-64, 2.0::float-little-64>>
      assert Input.pack!([{1, nil}]).validity == <<0>>
      assert Input.pack!([1, 2], [nil, 3]).validity == <<0, 1>>
    end

    test "values use the index" do
      assert %{x: <<>>, x_type: :index, shape: :values} = Input.pack!([1.0, 2.0])
      assert %{shape: :values, validity: <<0, 1>>} = Input.pack!([nil, 2.0])
    end

    test "nothing" do
      assert %{x: <<>>, y: <<>>, validity: <<>>} = Input.pack!([])
      assert %{x: <<>>, y: <<>>, validity: <<>>} = Input.pack!([], [])
    end

    test "the limits of i64" do
      p = Input.pack!([-(2 ** 63), 2 ** 63 - 1], [0, 0])
      assert p.x == <<-(2 ** 63)::little-signed-64, 2 ** 63 - 1::little-signed-64>>
    end
  end

  describe "refused" do
    for {name, args, message} <- [
          {"nil x", [[{1, 1}, {nil, 1.0}]], ~r/x.*row 1/},
          {"a value among points", [[{1, 2}, 3]], ~r/row 1/},
          {"a point among values", [[1, {1, 2}]], ~r/row 1/},
          {"a point after a missing value", [[nil, {1, 2}]], ~r/row 1/},
          {"a triple", [[{1, 2, 3}]], ~r/row 0/},
          {"text", [["a"]], ~r/row 0/},
          {"text as y", [[{1, "a"}]], ~r/y.*row 0/},
          {"text as x", [["a"], [1]], ~r/x.*row 0/},
          {"unequal columns", [[1, 2], [1, 2, 3]], ~r/length/},
          {"x beyond i64", [[0, 2 ** 63], [1, 1]], ~r/x.*row 1/},
          {"integer x that a float cannot hold", [[2 ** 53 + 1, 1.0e16], [1, 1]], ~r/x.*row 0/},
          {"huge integer x among floats", [[0.5, 10 ** 400], [1, 1]], ~r/x.*row 1/},
          {"y beyond f64", [[1, 10 ** 400]], ~r/y.*row 1/}
        ] do
      test name do
        assert_raise ArgumentError, unquote(Macro.escape(message)), fn ->
          apply(Input, :pack!, unquote(Macro.escape(args)))
        end
      end
    end
  end

  describe "picking" do
    test "keeps the original terms" do
      assert Input.pick(:points, [{1, 5}, {2, 6.0}, {3, 7}], [0, 2]) == [{1, 5}, {3, 7}]
      assert Input.pick(:values, [5, 6, 7], [0, 2]) == [{0, 5}, {2, 7}]
      assert Input.pick(:columns, {[1, 2], [3, 4]}, [1]) == {[2], [4]}
      assert Input.pick(:values, [5, 6], []) == []
    end
  end
end
