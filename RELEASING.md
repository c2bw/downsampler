# Releasing

1. Set the version in `mix.exs` and push a tag such as `v0.1.0`. The workflow `release.yml` builds
   the libraries and attaches them to a draft release.
2. Download them into a directory `precompiled` and publish the release.
3. `mix hemoplague.precompile --checksums precompiled`
4. `mix hex.publish`
5. Delete `hemoplague.checksums.json`. The package has it, and Git ignores it. While it is there, local
   builds use the published libraries and not the sources in `native/`.

`gh workflow run release.yml` builds and tests the libraries without a release.

A change to a file in `native/` after step 1 needs new libraries.
