# Benchmarks

Medians, measured with an Intel Xeon Gold 5118 at 2.3 GHz with 24 threads, Elixir 1.20.2, Erlang/OTP 29
and Blood 0.0.22. The scripts and the raw output are in
[`bench/`](https://github.com/c2bw/downsampler/tree/main/bench).

## Packed input

A simulated CPU series and a target of 1,000, in milliseconds, Blood / Elixir:

| Rows | EveryNth | MinMax | M4 | MinMaxLTTB | LTTB |
| --- | --- | --- | --- | --- | --- |
| 10,000 | 0.03 / 0.44 | 0.08 / 1.5 | 0.06 / 1.4 | 0.26 / 5.0 | 0.14 / 4.5 |
| 100,000 | 0.17 / 3.0 | 0.36 / 9.5 | 0.65 / 9.8 | 0.65 / 15 | 0.92 / 25 |
| 1,000,000 | 2.0 / 31 | 3.6 / 107 | 3.1 / 99 | 4.2 / 132 | 7.7 / 252 |
| 10,000,000 | 21 / - | 35 / - | 35 / - | 38 / - | 80 / - |

MinMaxLTTB pays off on long series. At 10,000 rows LTTB is faster.

## Lists

A list of 1,000,000 points, MinMaxLTTB and a target of 1,000, in milliseconds:

| Step | Time |
| --- | --- |
| Packing the list | 147 |
| Selecting | 5.6 |
| Picking the points | 23 |
| The whole call | 220 |

Nearly all of the time is conversion, which the native backend cannot make faster. Keep long series
packed if you can.

## Many callers

MinMaxLTTB on 1,000,000 packed rows, for 3 seconds:

| Callers | Calls per second | Rows per second |
| --- | --- | --- |
| 1 | 187 | 0.19 billion |
| 6 | 992 | 0.99 billion |
| 24 | 2,868 | 2.9 billion |
| 48 | 3,286 | 3.3 billion |

The memory of the VM did not grow with the number of callers.

## Other processes

How late a process wakes up that sleeps for 1 ms, while others run LTTB on 1,000,000 rows without
pause:

| Callers | Median | 99 percent | Longest |
| --- | --- | --- | --- |
| none | 1.0 ms | 1.1 ms | 2.9 ms |
| 1 | 1.0 ms | 1.2 ms | 3.6 ms |
| 12 | 1.0 ms | 1.3 ms | 3.9 ms |
| 24 | 2.0 ms | 6.3 ms | 10.1 ms |

With 24 callers all processors are busy, and the other processes have to share them.
