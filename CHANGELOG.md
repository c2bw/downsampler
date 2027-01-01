# Changelog

## 0.2.2

The precompiled libraries for Linux run on every x86-64 and arm64 processor, through Hemoplague 0.1.6.
Before, they needed AVX2 on x86-64, or the dot product instructions on arm64, and could crash the VM
without them.

## 0.2.1

Builds with Blood 0.0.23, through Hemoplague 0.1.2, and no longer with 0.0.22.

## 0.2.0

- `gap_policy: :strict` keeps every gap and every stretch, and raises if the target is too small for
  that. `minimum_target/2` returns the target that is needed. `:adaptive` is the default and works as
  before.
- `multivariate_indices/4` and `multivariate_segments/4` select one list of rows for several columns, with
  normalization, weights and a choice of score. Also for packed columns, of which the native backend
  copies none.
- `Downsampler.Binary.downsample/4` and `multivariate_downsample/4` return the values of the selected rows,
  and `Downsampler.Binary.gather/3` those at any indices.

## 0.1.1

Precompiled libraries for Alpine Linux, on x86-64 and arm64.

## 0.1.0

First version: LTTB, MinMax, MinMaxLTTB, M4 and EveryNth for lists, rows of any shape and packed
binaries, with gaps, a native backend in Blood and one in Elixir. LTTB for streams.
