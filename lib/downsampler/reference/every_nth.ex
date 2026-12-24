defmodule Downsampler.Reference.EveryNth do
  @moduledoc false

  def run(%{count: count}, target, _config),
    do: for(i <- 0..(target - 1), do: div(i * count, target))
end
