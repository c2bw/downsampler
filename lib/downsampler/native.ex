if Downsampler.NativeBuild.decide() == :build do
  try do
    defmodule Downsampler.Native do
      @moduledoc false
      # The backend in Blood. Everything but the binding is in native/.

      @version Mix.Project.config()[:version]

      use Hemoplague,
        source: "native",
        namespace: "downsampler",
        precompiled: "https://github.com/c2bw/downsampler/releases/download/v#{@version}",
        schedule: :dirty_cpu,
        structs: %{"downsampler.Config" => Downsampler.Config}

      native(:select)
      native(:downsample)
      native(:select_many)
      native(:gather)
      native(:both)
    end
  rescue
    error in CompileError ->
      message =
        error.description <>
          "\n\nDownsampler also works without its native backend. To compile it without, set the " <>
          "environment variable DOWNSAMPLER_NATIVE=0."

      reraise %{error | description: message}, __STACKTRACE__
  end
else
  IO.puts(
    "Downsampler is compiled without its native backend and will use pure Elixir. See the guide " <>
      "native_backend."
  )
end
