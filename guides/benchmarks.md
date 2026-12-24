# Benchmarks

Medians, measured with an Intel Xeon Gold 5118 at 2.3 GHz with 24 threads, Elixir 1.20.2, Erlang/OTP 29
and Blood 0.0.22. The scripts and the raw output are in
[`bench/`](https://github.com/c2bw/downsampler/tree/main/bench).

## Packed input

A simulated CPU series and a target of 1,000, in milliseconds, Blood / Elixir:

| Rows | EveryNth | MinMax | M4 | MinMaxLTTB | LTTB |
| --- | --- | --- | --- | --- | --- |
| 10,000 | 0.03 / 0.42 | 0.09 / 1.4 | 0.07 / 1.3 | 0.25 / 5.0 | 0.29 / 4.0 |
| 100,000 | 0.18 / 4.3 | 0.42 / 13 | 0.45 / 11 | 0.73 / 16 | 0.99 / 45 |
| 1,000,000 | 2.6 / 35 | 4.1 / 112 | 2.9 / 112 | 5.0 / 117 | 9.3 / 298 |
| 10,000,000 | 19 / - | 31 / - | 29 / - | 33 / - | 77 / - |

MinMaxLTTB pays off on long series. At 10,000 rows both take about as long.

## Several columns

One selection for all columns, and LTTB for each column on its own, in milliseconds, with Blood and a
target of 1,000. The second gives other rows for each column, so only the cost can be compared.

| Columns | 100,000 rows, together | On their own | 1,000,000 rows, together | On their own |
| --- | --- | --- | --- | --- |
| 1 | 1.0 | 1.0 | 7.3 | 7.5 |
| 2 | 1.4 | 2.0 | 13 | 16 |
| 4 | 2.5 | 4.1 | 22 | 34 |
| 8 | 4.7 | 8.1 | 40 | 67 |
| 16 | 9.5 | 17 | 78 | 137 |
| 32 | 19 | 32 | 161 | 270 |

10,000,000 rows of 4 columns take 226 ms. `score: :sum`, `normalize: :none` and other targets make little
difference. The Elixir backend takes 64 ms for 4 columns of 100,000 rows.

A call for 32 columns of 1,000,000 rows needed no measurable memory on top. With 40 columns, of which 8
are copied, it was 62 MB, and with 8 columns whose 10,000 outages were bridged 88 MB.

## Strict gaps

LTTB on 1,000,000 rows with Blood, in milliseconds:

| Outages | Target | Adaptive | Strict |
| --- | --- | --- | --- |
| none | 1,000 | 7.4 | 7.3 |
| 4 | 1,000 | 9.9 | 9.9 |
| 199 | 1,000 | 10 | 10 |
| 9,999 | 1,000 | 32, all bridged | 4.6, refused |
| 9,999 | 20,000 | 34, all bridged | 5.9 |
| 9,999 | 40,000 | 13 | 13 |

Bridging copies the rows without the gaps, which strict gaps never need.

## Values of the selected rows

MinMaxLTTB on packed x and y with Blood, in milliseconds:

| Rows | Target | Only indices | Then gathered in Elixir | Then `gather/3` | `downsample/4` |
| --- | --- | --- | --- | --- | --- |
| 100,000 | 1,000 | 0.68 | 0.85 | 0.72 | 0.69 |
| 1,000,000 | 1,000 | 3.7 | 3.9 | 3.8 | 3.7 |
| 1,000,000 | 500,000 | 30 | 103 | 44 | 40 |

For the few points of a chart the way hardly matters. For many values it does: `gather/3` takes 100,000 of
them in 1.7 ms, and Elixir in 8.0 ms.

## A dashboard

30 days of CPU, memory, network and disk with a row every 5 seconds, which are 518,400 rows, integer
timestamps, four outages and strict gaps. `multivariate_downsample/4` returns 1,000 rows of all columns:

| | |
| --- | --- |
| Time of a call | 24 ms |
| Input | 20.7 MB |
| Result | 40 KB |
| Calls per second with 1, 6 and 24 callers | 41, 221 and 454 |

MinMaxLTTB for each of the four on its own takes 25 ms.

## Lists

A list of 1,000,000 points, MinMaxLTTB and a target of 1,000, in milliseconds:

| Step | Time |
| --- | --- |
| Packing the list | 109 |
| Selecting | 3.7 |
| Picking the points | 18 |
| The whole call | 181 |

Nearly all of the time is conversion, which the native backend cannot make faster. Keep long series
packed if you can.

## Many callers

MinMaxLTTB on 1,000,000 packed rows, for 3 seconds:

| Callers | Calls per second | Rows per second |
| --- | --- | --- |
| 1 | 246 | 0.25 billion |
| 6 | 1,235 | 1.2 billion |
| 24 | 3,445 | 3.4 billion |
| 48 | 3,766 | 3.8 billion |

The memory of the VM did not grow with the number of callers.

## Other processes

How late a process wakes up that sleeps for 1 ms, while others run LTTB on 1,000,000 rows without
pause:

| Callers | Median | 99 percent | Longest |
| --- | --- | --- | --- |
| none | 1.0 ms | 1.1 ms | 1.2 ms |
| 1 | 1.0 ms | 1.1 ms | 2.4 ms |
| 12 | 1.0 ms | 1.7 ms | 3.2 ms |
| 24 | 2.1 ms | 7.6 ms | 13.1 ms |

With 24 callers all processors are busy, and the other processes have to share them.
