defmodule Downsampler.RefusedBloodTest do
  use ExUnit.Case, async: true

  # Needs a system that Blood runs on.
  @moduletag :compiler

  # A project of its own, as this one is already compiled. Its build directory is kept, so that
  # only the first run compiles the dependencies.
  @build Mix.Project.build_path() <> "_refused"

  @tag timeout: 300_000
  test "a Blood version that Hemoplague refuses: the error says how to do without" do
    blood = Path.join(System.tmp_dir!(), "blood-#{System.unique_integer([:positive])}")
    File.write!(blood, "#!/bin/sh\necho 'blood 9.9.9'\n")
    File.chmod!(blood, 0o755)
    on_exit(fn -> File.rm(blood) end)
    File.rm_rf!(Path.join(@build, "lib/downsampler"))

    env = [
      {"MIX_BUILD_PATH", @build},
      {"MIX_ENV", "prod"},
      {"HEMOPLAGUE_BLOOD", blood},
      {"HEMOPLAGUE_BUILD", "1"},
      {"DOWNSAMPLER_NATIVE", nil}
    ]

    root = Path.dirname(__DIR__)
    {output, status} = System.cmd("mix", ["compile"], cd: root, env: env, stderr_to_stdout: true)
    assert status != 0
    assert output =~ "Blood 9.9.9"
    assert output =~ "DOWNSAMPLER_NATIVE=0"

    env = [{"DOWNSAMPLER_NATIVE", "0"} | List.keydelete(env, "DOWNSAMPLER_NATIVE", 0)]
    {output, status} = System.cmd("mix", ["compile"], cd: root, env: env, stderr_to_stdout: true)
    assert status == 0
    assert output =~ "without its native backend"
  end
end
