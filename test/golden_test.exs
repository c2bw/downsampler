defmodule Downsampler.GoldenTest do
  # The rows that other implementations select. See fixtures/generate/README.md.
  use ExUnit.Case, async: true

  import Downsampler.Case

  @files Path.wildcard(Path.join(__DIR__, "fixtures/golden/*.json"))

  test "few cases are excluded" do
    cases = for file <- @files, case <- read(file)["cases"], do: case["excluded"]
    assert length(cases) == 96
    excluded = Enum.count(cases, & &1)
    if excluded > 0, do: IO.puts("#{excluded} golden cases are excluded")
    assert excluded <= 9
  end

  for backend <- backends(), file <- @files do
    @backend backend
    @file_name file

    test "#{backend}: #{Path.basename(file, ".json")}" do
      data = read(@file_name)

      for %{"excluded" => false} = case <- data["cases"] do
        algorithm = String.to_atom(case["algorithm"])
        by = if case["bucket_by"], do: [bucket_by: String.to_atom(case["bucket_by"])]
        opts = [algorithm: algorithm] ++ (by || [])

        assert {opts, case["target"],
                indices(@backend, data["x"], data["y"], case["target"], opts)} ==
                 {opts, case["target"], case["indices"]}
      end
    end
  end

  defp read(file), do: file |> File.read!() |> :json.decode()
end
