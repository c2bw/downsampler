defmodule Downsampler.DocsTest do
  use ExUnit.Case, async: true

  @guides ~w(getting_started choosing_an_algorithm multivariate binary_format precision_and_limits native_backend benchmarks)

  doctest_file("README.md")
  doctest_file("guides/getting_started.md")
  doctest_file("guides/multivariate.md")
  doctest_file("guides/binary_format.md")
  doctest_file("guides/precision_and_limits.md")

  test "relative links lead to files that exist" do
    for file <- ["README.md" | Enum.map(@guides, &"guides/#{&1}.md")],
        [_, link] <- Regex.scan(~r/\]\(([^)#]+)[^)]*\)/, File.read!(file)),
        not String.starts_with?(link, "http") do
      assert File.exists?(Path.join(Path.dirname(file), link)), "#{file} links to #{link}"
    end
  end
end
