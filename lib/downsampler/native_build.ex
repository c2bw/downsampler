defmodule Downsampler.NativeBuild do
  @moduledoc false
  # Decides at compile time whether to build `Downsampler.Native`. Hemoplague fails to compile if
  # it finds neither the Blood compiler nor a precompiled library, but this library also works
  # without either.

  @checksums "hemoplague.checksums.json"

  def decide do
    decide(System.get_env("DOWNSAMPLER_NATIVE"), checksums(), target(), blood())
  end

  @doc "`checksums` are nil if everything is built from source."
  def decide(variable, checksums, target, blood)
  def decide(value, _, _, _) when value in ["1", "true"], do: :build
  def decide(value, _, _, _) when value in ["0", "false"], do: :skip
  def decide(_, nil, _, nil), do: :skip
  def decide(_, nil, _, _), do: :build

  # Where checksums exist, Hemoplague refuses systems that they do not name.
  def decide(_, checksums, target, _) do
    names = for {_, entry} <- checksums, {name, _} <- entry["files"], do: name

    if target && Enum.any?(names, &String.contains?(&1, "-#{target}-")),
      do: :build,
      else: :skip
  end

  @doc "The system as the names of precompiled libraries have it."
  def target(architecture \\ to_string(:erlang.system_info(:system_architecture))) do
    cpu = architecture |> String.split("-") |> hd()
    cpu = if cpu in ["arm64", "arm"], do: "aarch64", else: cpu

    cond do
      architecture =~ "linux-musl" -> cpu <> "-linux-musl"
      architecture =~ "linux" -> cpu <> "-linux-gnu"
      architecture =~ "apple-darwin" -> cpu <> "-macos"
      true -> nil
    end
  end

  defp checksums do
    from_source? =
      Application.get_env(:hemoplague, :build, false) or
        System.get_env("HEMOPLAGUE_BUILD", "") not in ["", "0", "false"]

    with false <- from_source?, {:ok, json} <- File.read(@checksums) do
      :json.decode(json)
    else
      _ -> nil
    end
  end

  # Where Hemoplague looks for the compiler.
  defp blood do
    configured =
      Application.get_env(:hemoplague, :blood) || System.get_env("HEMOPLAGUE_BLOOD")

    if configured in [nil, ""] do
      home = Path.join([System.user_home() || "/", ".blood", "bin", "blood"])
      System.find_executable("blood") || System.find_executable(home)
    else
      configured
    end
  end
end
