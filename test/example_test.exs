defmodule Downsampler.ExampleTest do
  use ExUnit.Case, async: true

  @tag :tmp_dir
  @tag timeout: 60_000
  test "the example writes one page that needs nothing else", %{tmp_dir: dir} do
    path = Path.join(dir, "compare.html")
    argv = System.argv()

    try do
      System.argv(["--rows", "5000", "--out", path])
      ExUnit.CaptureIO.capture_io(fn -> Code.eval_file("examples/compare.exs") end)
    after
      System.argv(argv)
    end

    page = File.read!(path)
    for outside <- ["http://", "https://", "src=", "@import", "url("], do: refute(page =~ outside)
    for name <- ~w(LTTB MinMax MinMaxLTTB M4 EveryNth), do: assert(page =~ ~s("name":"#{name}"))
    refute page =~ "__DATA__"
  end
end
