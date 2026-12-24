defmodule Downsampler.NativeBuildTest do
  use ExUnit.Case, async: true

  alias Downsampler.NativeBuild

  @checksums %{
    "Downsampler.Native" => %{
      "source" => "abc",
      "files" => %{"Downsampler.Native-x86_64-linux-gnu-0123.nif" => "def"}
    }
  }

  test "the variable decides if it is set" do
    assert NativeBuild.decide("1", nil, nil, nil) == :build
    assert NativeBuild.decide("true", nil, nil, nil) == :build
    assert NativeBuild.decide("0", @checksums, "x86_64-linux-gnu", "/bin/blood") == :skip
    assert NativeBuild.decide("false", @checksums, "x86_64-linux-gnu", "/bin/blood") == :skip
  end

  test "a precompiled library for the system is enough" do
    assert NativeBuild.decide(nil, @checksums, "x86_64-linux-gnu", nil) == :build
    assert NativeBuild.decide("", @checksums, "x86_64-linux-gnu", nil) == :build
  end

  test "a compiler is enough" do
    assert NativeBuild.decide(nil, nil, "x86_64-linux-gnu", "/bin/blood") == :build
  end

  test "neither" do
    assert NativeBuild.decide(nil, nil, "x86_64-linux-gnu", nil) == :skip
    assert NativeBuild.decide(nil, @checksums, "x86_64-linux-musl", nil) == :skip
    assert NativeBuild.decide(nil, @checksums, nil, nil) == :skip
  end

  test "checksums without this system would fail to compile, unless told to build" do
    assert NativeBuild.decide(nil, @checksums, "aarch64-macos", "/bin/blood") == :skip
  end

  test "the name of the system" do
    assert NativeBuild.target("x86_64-pc-linux-gnu") == "x86_64-linux-gnu"
    assert NativeBuild.target("aarch64-unknown-linux-musl") == "aarch64-linux-musl"
    assert NativeBuild.target("aarch64-apple-darwin24.1.0") == "aarch64-macos"
    assert NativeBuild.target("win32") == nil
  end
end
