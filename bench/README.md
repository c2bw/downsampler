# Benchmarks

Each script runs on its own, from the root of the project. Run them one at a time, on a machine that
does nothing else.

| Script | Shows |
| --- | --- |
| `mix run bench/algorithms.exs` | All algorithms on both backends with Benchee. `--rows`, `--target`, `--data` and `--backend` change the call. |
| `mix run bench/algorithms.exs --full` | The median for eight series, up to 10,000,000 rows and four targets, as CSV. Takes about a minute. |
| `mix run bench/gaps.exs` | Adaptive against strict gaps, from none to 10,000. |
| `mix run bench/multivariate.exs` | One selection for 1 to 32 columns, against LTTB for each. |
| `mix run bench/gather.exs` | The ways to the values of the selected rows. |
| `mix run bench/dashboard.exs` | 30 days of four signals to 1,000 points, also with many callers. |
| `mix run bench/conversion.exs` | What lists cost: packing, selecting, and picking the original terms. |
| `mix run bench/concurrency.exs` | Many callers at once, and the growth of the resident memory. |
| `mix run bench/schedulers.exs` | How late other processes wake up while the library works. |
| `elixir bench/ex_lttb.exs` | LTTB of this library against the Hex package ex_lttb 0.3.0. |
| `mix run bench/quick.exs` | The native backend in a few seconds, for work on the kernels. |

The series are made by `datasets.exs` from a fixed seed: `cpu`, `memory`, `network`, `walk`, `sine`,
`spikes`, `constant` and `irregular`. All but the last have a row every 5 seconds.

## Results

`results/` has the raw output of the latest run of each script, except `quick.exs`. The tables are in
[the guide](../guides/benchmarks.md). Other programs were running on the machine, and single results
vary by up to about 50 percent.

Above 10,000 rows, the grid runs Elixir only for `cpu` with a target of 1,000, and not at all for
10,000,000 rows.
