# Golden vectors

The files in `../golden` say which rows other implementations select:

- LTTB: the original flot-downsample by Sveinn Steinarsson, copied into `lttb.js`
- MinMax, M4 and EveryNth: tsdownsample 0.1.5.1
- MinMaxLTTB: MinMax of tsdownsample followed by LTTB of flot-downsample. tsdownsample's own LTTB
  takes the middle of a bucket's first and last x for the average x, so it can select other rows.

Both compute the limits of buckets with floating point numbers, and this library exactly. A case where
the limits differ is marked as `excluded`, and so is one where an M4 bucket has 3 or 4 rows, as
tsdownsample then returns the whole bucket. At the moment there is no such case.

To write the files again, with Node.js, Python 3, tsdownsample 0.1.5.1 and NumPy 2:

```sh
python3 test/fixtures/generate/generate.py
```

Without pip, download both wheels from PyPI, unpack them into a directory with `python3 -m zipfile -e`,
and set `PYTHONPATH` to it.
