# Precision and limits

## Data

| Case | What happens |
| --- | --- |
| No rows | an empty result |
| Target at or above the number of rows | all rows that are not missing |
| Target below the minimum of the algorithm | raises, however few rows there are |
| Target below what strict gaps need | raises, with the target that is needed |
| x decreases | raises. Nothing is sorted for you |
| Equal x | fine, their order is kept |
| Columns of different length | raises |
| `nil` as y, or validity 0 | a missing row: never selected, and a gap |
| The same in one of several columns | the row is missing for all of them |
| `nil` as x | raises |
| NaN or infinity in y | raises, unless the row is missing |
| NaN or infinity in x | raises, also if the row is missing |

Everything raises `ArgumentError`.

## Numbers

- **Timestamps stay exact.** If all x are integers they are used as 64-bit integers, and only
  differences of near rows become floats. Nanoseconds since 1970 work.
- **Do not mix floats and large integers as x.** One float makes all x floats. An integer that a
  float cannot hold exactly then raises, instead of moving a point.
- **y are compared as 64-bit floats.** Integers above 2^53 can compare as equal although they are
  not. The returned terms are still your own.
- **Very large y are fine**, up to the largest float.
- **Several columns are normalized without rounding their values.** Only the areas are scaled. Another
  unit for a column selects the same rows, apart from rows whose scores are equal or nearly so.

```elixir
iex> Downsampler.lttb([{1.5, 0}, {9_007_199_254_740_993, 1}], 2)
** (ArgumentError) x at row 1 would lose precision, as other x are floats: 9007199254740993
```

## Limits

- Integers as x must fit into 64 signed bits, and so must the difference between the first and last.
- A call takes at most 4,294,967,295 rows.
- The whole series must be in memory, except with `Downsampler.stream/3`, which only does LTTB.

## Same rows from both backends

Both backends do the same float operations in the same order, so they select the same rows and not just
similar ones. The tests compare them on thousands of random series for each algorithm, on
Linux with x86-64 and arm64 and on macOS with arm64.
