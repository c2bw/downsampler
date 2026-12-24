defmodule Downsampler.ExampleTest do
  # Not async, as both examples read the arguments of the VM.
  use ExUnit.Case

  @moduletag :tmp_dir
  @moduletag timeout: 60_000

  test "compare.exs writes one page that needs nothing else", %{tmp_dir: dir} do
    page = page("compare", dir)
    for name <- ~w(LTTB MinMax MinMaxLTTB M4 EveryNth), do: assert(page =~ ~s("name":"#{name}"))
  end

  test "dashboard.exs writes one page that needs nothing else", %{tmp_dir: dir} do
    page = page("dashboard", dir)
    assert page =~ "is insufficient to preserve"
    for way <- ~w(shared none weights each), do: assert(page =~ ~s("id":"#{way}"))
  end

  defp page(name, dir) do
    path = Path.join(dir, "#{name}.html")
    argv = System.argv()

    try do
      System.argv(["--rows", "5000", "--out", path])
      ExUnit.CaptureIO.capture_io(fn -> Code.eval_file("examples/#{name}.exs") end)
    after
      System.argv(argv)
    end

    page = File.read!(path)
    for outside <- ["http://", "https://", "src=", "@import", "url("], do: refute(page =~ outside)
    refute page =~ "__DATA__"
    page
  end
end
