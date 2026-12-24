defmodule Downsampler.NativeTest do
  use ExUnit.Case, async: true

  @forced System.get_env("DOWNSAMPLER_NATIVE") in ["1", "true"]

  test "a forced native build is there" do
    if @forced, do: assert(Downsampler.native_available?())
  end

  if Downsampler.native_available?() do
    test "auto takes the native backend" do
      assert Downsampler.Backend.module!(:auto) == Downsampler.Native
      assert Downsampler.Backend.module!(:blood) == Downsampler.Native
      assert Downsampler.Backend.module!(:elixir) == Downsampler.Reference
    end
  end
end
