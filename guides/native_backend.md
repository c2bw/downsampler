# The native backend

`Downsampler.native_available?/0` tells whether it was compiled in. `backend: :auto`, the default,
uses it then. `backend: :blood` raises if it is missing, and `backend: :elixir` always uses Elixir.

A native call that fails raises. It is not repeated in Elixir.

## Installation

When the package is compiled, it takes the first that applies:

1. `DOWNSAMPLER_NATIVE=0` skips the native backend, `DOWNSAMPLER_NATIVE=1` insists on it.
2. The package names a precompiled library for your system: it is downloaded from the releases on
   GitHub, and its SHA-256 is checked.
3. The package names precompiled libraries, but none for your system: Elixir only.
4. The package names none, and the [Blood](https://blood-lang.org) compiler is found: it is built.
5. Elixir only.

`HEMOPLAGUE_BUILD=1` ignores precompiled libraries and builds. After changing a variable, run
`mix deps.compile downsampler --force`.

Blood is looked for in `config :hemoplague, blood: path`, `HEMOPLAGUE_BLOOD`, `PATH` and
`~/.blood/bin`. Hemoplague needs a certain version of it and a C compiler. `mix hemoplague.doctor`
checks both.

There are precompiled libraries for:

| System | x86-64 | arm64 |
| --- | --- | --- |
| Linux with glibc 2.34 or later, such as Debian 12, Ubuntu 22.04 and RHEL 9 | yes | yes |
| Alpine Linux | yes | yes |
| macOS | no | yes |

With an older glibc they do not load, and calls then raise. Set `DOWNSAMPLER_NATIVE=0` there, or build
with Blood. Blood itself does not run on Alpine Linux and on Macs with an Intel processor.

## In the BEAM

- Every call runs on a dirty CPU scheduler, so that long ones do not hold up other processes. There
  are as many of these as processors. More callers wait in line.
- With as many busy callers as processors, native calls and ordinary schedulers compete for the
  same processors, and other processes become slower. Limit the number of callers if that matters.
- Input is read where it is and not kept. Results are ordinary binaries.
- Hemoplague reads a binary without a copy only if it is an argument of its own, and not in a list. A
  selection for several columns has 32 arguments for them, and copies the columns after those.
- The Elixir backend selects from 10,000 rows on in a short-lived process of its own. This keeps the
  list of the caller out of its garbage collections.
- A native call cannot be interrupted. 10,000,000 rows take 20 to 80 ms, and four columns of
  them 230 ms.
