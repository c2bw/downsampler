"""Writes the golden vectors with tsdownsample and flot-downsample. See README.md."""

import json
import pathlib
import subprocess

import numpy as np
import tsdownsample as ts

HERE = pathlib.Path(__file__).parent
GOLDEN = HERE.parent / "golden"
RATIO = 4


def generator(seed):
    """A small linear congruential generator, so that no library decides the numbers."""
    state = seed
    while True:
        state = (state * 6364136223846793005 + 1442695040888963407) % 2**64
        yield state >> 33


def distinct(values):
    """Integers with the same shape and no two equal: 20011 is prime and above all row counts."""
    return [v * 20011 + (i * 7919) % 20011 for i, v in enumerate(values)]


def walk(n, seed):
    r, at, out = generator(seed), 0, []
    for _ in range(n):
        at += next(r) % 21 - 10
        out.append(at)
    return list(range(n)), distinct(out)


def spikes(n, seed):
    r = generator(seed)
    out = [next(r) % 5000 if next(r) % 97 == 0 else next(r) % 10 for _ in range(n)]
    return list(range(n)), distinct(out)


def irregular(n, seed):
    """Steps of 1 to 9 ms with an outage, from a current Unix time."""
    r, x = generator(seed), [1_700_000_000_000]
    for i in range(1, n):
        x.append(x[-1] + (n * 2 if i == n // 3 else next(r) % 9 + 1))
    return x, walk(n, seed + 1)[1]


def lttb(cases):
    run = subprocess.run(
        ["node", HERE / "lttb.js"], input=json.dumps(cases), capture_output=True, text=True, check=True
    )
    return json.loads(run.stdout)


# Limits of buckets as upstream computes them and as they are exactly. Where they differ, so may the
# selected rows.


def lttb_differs(n, target):
    every = (n - 2) / (target - 2)
    return any(int(i * every) != i * (n - 2) // (target - 2) for i in range(target - 1))


def count_buckets(n, k):
    block = (n - 1) / k
    exact = [(i + 1) * (n - 1) // k + 1 for i in range(k)]
    return exact, exact != [int(block * (i + 1)) + 1 for i in range(k)]


def x_buckets(x, k):
    step = x[-1] / k - x[0] / k
    width = x[-1] - x[0]
    x = np.array(x, dtype=np.int64)
    exact = [x[0] + width * (i + 1) // k for i in range(k)]
    floats = [int(float(x[0]) + step * ((i + 1) / 2) + step * ((i + 1) / 2) + 1e-12) for i in range(k)]
    a, b = np.searchsorted(x, exact, "right"), np.searchsorted(x, floats, "right")
    # Upstream may end the last bucket one row early or late, never the ones before.
    return a.tolist(), a.tolist() != b.tolist()


def small(ends):
    """Upstream returns all rows of an M4 bucket with 3 or 4 rows. We return the four roles."""
    return any(size in (3, 4) for size in np.diff([0] + ends).tolist())


def cases_for(x, y, target):
    n = len(y)
    xa, ya = np.array(x, dtype=np.int64), np.array(y, dtype=np.float64)

    def buckets(xs, k, by):
        return count_buckets(len(xs), k) if by == "count" else x_buckets(xs, k)

    def run(downsampler, xs, ys, out, by):
        args = (ys,) if by == "count" else (xs, ys)
        return sorted(set(downsampler.downsample(*args, n_out=out).tolist()))

    out = [
        {
            "algorithm": "lttb",
            "indices": lttb([{"x": x, "y": y, "target": target}])[0],
            "excluded": lttb_differs(n, target),
        },
        {
            "algorithm": "every_nth",
            "indices": ts.EveryNthDownsampler().downsample(ya, n_out=target).tolist(),
            "excluded": [int(n / target * i) for i in range(target)] != [i * n // target for i in range(target)],
        },
    ]

    for by in ("count", "x"):
        for name, downsampler, size in (
            ("minmax", ts.MinMaxDownsampler(), 2),
            ("m4", ts.M4Downsampler(), 4),
        ):
            ends, differs = buckets(x, target // size, by)
            out.append(
                {
                    "algorithm": name,
                    "bucket_by": by,
                    "indices": run(downsampler, xa, ya, target, by),
                    "excluded": differs or (name == "m4" and small(ends)),
                }
            )

        assert n // target > RATIO
        _, differs = buckets(x[1:-1], target * RATIO // 2, by)
        inner = run(ts.MinMaxDownsampler(), xa[1:-1], ya[1:-1], target * RATIO, by)
        rows = [0] + [i + 1 for i in inner] + [n - 1]
        picked = lttb([{"x": [x[i] for i in rows], "y": [y[i] for i in rows], "target": target}])[0]
        out.append(
            {
                "algorithm": "minmax_lttb",
                "bucket_by": by,
                "indices": [rows[i] for i in picked],
                "excluded": differs or lttb_differs(len(rows), target),
            }
        )

    for case in out:
        case["target"] = target
    return out


def main():
    GOLDEN.mkdir(exist_ok=True)
    for name, series in (("walk", walk), ("spikes", spikes), ("irregular", irregular)):
        for n, targets in ((1000, (20, 100)), (10_000, (100, 500))):
            x, y = series(n, 42)
            cases = [case for t in targets for case in cases_for(x, y, t)]
            data = {"x": x, "y": y, "cases": cases}
            (GOLDEN / f"{name}_{n}.json").write_text(json.dumps(data, separators=(",", ":")) + "\n")
            print(name, n, len(cases), "cases,", sum(c["excluded"] for c in cases), "excluded")


main()
