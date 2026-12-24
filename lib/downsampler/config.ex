defmodule Downsampler.Config do
  @moduledoc false
  # What a backend is told. The Blood backend has a struct with the same fields.

  @type limit :: {:i64, integer()} | {:f64, float()}

  @type t :: %__MODULE__{
          algorithm: :lttb | :minmax | :minmax_lttb | :m4 | :every_nth,
          # With :index the x column is empty, and the x of a row is its index.
          x_type: :index | :i64 | :f64,
          bucket_by: :x | :count,
          ratio: pos_integer(),
          max_gap: nil | limit(),
          gap_policy: :adaptive | :strict,
          x_range: nil | {limit(), limit()}
        }

  @enforce_keys [:algorithm, :x_type]
  defstruct [
    :algorithm,
    :x_type,
    bucket_by: :x,
    ratio: 4,
    max_gap: nil,
    gap_policy: :adaptive,
    x_range: nil
  ]
end
