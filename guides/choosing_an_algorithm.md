# Choosing an algorithm

Take MinMaxLTTB, the default, unless one of these applies:

- **The line must look like all of the data, pixel for pixel.** M4 with a target of four times the
  width in pixels, and `:x_range` set to the axis. It needs more points than the others.
- **Every extreme counts more than the shape.** MinMax.
- **There are at most some ten thousand rows.** LTTB is just as fast then, and simpler.
- **You need a baseline to compare with.** EveryNth.

| | LTTB | MinMaxLTTB | MinMax | M4 | EveryNth |
| --- | --- | --- | --- | --- | --- |
| Smallest target | 2 | 2 | 2 | 4 | 1 |
| Points | the target | the target | at most the target | at most the target | the target |
| First and last row | kept | kept | not always | kept | the first |
| Lowest and highest y | usually | usually | kept | kept | by chance |
| Buckets of | equal rows | equal rows, preselection as `:bucket_by` | `:bucket_by` | `:bucket_by` | - |
| Time | rows | rows, about half of LTTB if there are many | rows | rows | rows, to check them |

"The target" means as many, if there are that many rows. Kept rows are those within `:x_range` if it
is given, and for LTTB and MinMaxLTTB they are kept for each stretch between gaps.

## How they select

**LTTB** keeps the first and the last row and divides the others into buckets of equally many rows.
From each it takes the row that forms the largest triangle with the row taken before it and the
average of the next bucket.

**MinMax** makes `div(target, 2)` buckets and takes the first minimum and the first maximum of each.

**M4** makes `div(target, 4)` buckets and takes the first, minimum, maximum and last row of each. A
row with two roles is returned once.

**MinMaxLTTB** runs MinMax for `:preselection_ratio` times the target, 4 by default, and then LTTB on
what is left. A higher ratio comes closer to LTTB and takes longer.

**EveryNth** takes row `div(i * rows, target)` for each `i`.

If two rows are equally good, the earlier one is taken.

## Buckets by x or by count

MinMax and M4 divide x into equal widths. For rows at a steady rate that is the same as equal
counts. For irregular rows, `bucket_by: :x` gives each part of the chart the same number of points
and leaves empty parts empty. `bucket_by: :count` gives more points to where more rows are.

## Differences from tsdownsample

The Python library [tsdownsample](https://github.com/predict-idlab/tsdownsample) selects nearly the
same rows. There are two differences for LTTB, and thereby for MinMaxLTTB:

- The average point of the next bucket has the mean of its x, as in Steinarsson's thesis.
  tsdownsample takes the middle between its first and last x. For rows at a steady rate both are the
  same.
- Limits of buckets are whole-number arithmetic. tsdownsample uses floats, which can put a row on a
  limit into the other bucket.

It also returns rows twice, or whole small buckets, where this library returns fewer rows.
