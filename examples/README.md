# Examples

    mix run examples/compare.exs

writes `examples/compare.html`: three series, each drawn by all algorithms over the original, with a
control for the target.

    mix run examples/dashboard.exs

writes `examples/dashboard.html`: adaptive and strict gaps side by side, and three signals of very
different size that share their timestamps, with and without normalization and weights.

Open them in a browser. The pages need no network and no other file. `--rows 100000` changes the length
of the series and `--out page.html` the file.
