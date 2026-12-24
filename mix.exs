defmodule Downsampler.MixProject do
  use Mix.Project

  @version "0.1.1"
  @source_url "https://github.com/c2bw/downsampler"

  def project do
    [
      app: :downsampler,
      version: @version,
      elixir: "~> 1.17",
      elixirc_paths: if(Mix.env() == :test, do: ["lib", "test/support"], else: ["lib"]),
      test_ignore_filters: [~r"test/support/", ~r"test/fixtures/"],
      name: "Downsampler",
      description:
        "Downsample time series for charts, keeping spikes and trends: LTTB, MinMax, MinMaxLTTB, M4",
      source_url: @source_url,
      package: package(),
      docs: docs(),
      deps: deps()
    ]
  end

  def application, do: [extra_applications: []]

  defp deps do
    [
      {:hemoplague, "~> 0.1.0"},
      {:stream_data, "~> 1.1", only: [:dev, :test]},
      {:benchee, "~> 1.3", only: :dev, runtime: false},
      {:ex_doc, "~> 0.38", only: :dev, runtime: false}
    ]
  end

  defp package do
    [
      licenses: ["MIT"],
      links: %{"GitHub" => @source_url, "Changelog" => "#{@source_url}/blob/main/CHANGELOG.md"},
      # The checksums exist once the libraries of a release were built.
      files:
        ~w(lib guides .formatter.exs mix.exs README.md CHANGELOG.md LICENSE THIRD_PARTY_NOTICES.md) ++
          Path.wildcard("native/*.blood") ++ Path.wildcard("hemoplague.checksums.json")
    ]
  end

  defp docs do
    [
      main: "readme",
      source_ref: "v#{@version}",
      extras:
        ["README.md"] ++
          for(
            guide <-
              ~w(getting_started choosing_an_algorithm multivariate binary_format precision_and_limits native_backend benchmarks),
            do: "guides/#{guide}.md"
          ) ++ ["CHANGELOG.md", "THIRD_PARTY_NOTICES.md", LICENSE: []],
      groups_for_extras: [Guides: ~r/guides\//]
    ]
  end
end
