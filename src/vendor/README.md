# Vendored Vectorscan

This directory contains the Vectorscan 5.4.14 source tree from:

<https://github.com/VectorCamp/vectorscan/tree/vectorscan/5.4.14>

Vectorscan is licensed under the BSD 3-Clause license. See
`vectorscan/LICENSE` and `vectorscan/COPYING` for the upstream license text,
and `inst/COPYRIGHTS` for everything bundled.

The tree is not edited by hand. `tools/vendor/fetch` rebuilds it from the
release archive pinned in `tools/vendor/manifest.tsv`:

1. keeps the files listed in `tools/vendor/keep/vectorscan.txt` (upstream
   unit tests, command-line tools, examples, benchmarks, documentation and
   Chimera sources are left out);
2. applies the patches in `tools/patches/vectorscan/`, each of which
   explains itself in its header;
3. generates `src/parser/Parser.rl.cpp` and `src/parser/control_verbs.rl.cpp`
   with Ragel, so installing the package does not need Ragel;
4. records `tools/vendor/checksums.sha256`.

## Upstream reports and local workarounds

Defects found in Vectorscan, as reported upstream, and what the package does
about each until a release fixes it. Re-check them when updating the tree.

- [VectorCamp/vectorscan#451](https://github.com/VectorCamp/vectorscan/issues/451)
  (our #4): `vermicelliExec()` reads past the end of the input. Patch 0005.
- [VectorCamp/vectorscan#452](https://github.com/VectorCamp/vectorscan/issues/452)
  (our #60): stream and vectored modes can report a match again at a write
  boundary or the end of the data, when the pattern can also end there
  through `$`, `\z`, `\Z`, `\b` or `\B`. Not worked around: the package
  passes the repeats through and documents them (?hs_scan_vector,
  ?hs_stream_scan, ?hs_stream_close); tests/testthat/test-repeats.R pins
  the shapes, and `tools/fuzz/fuzz_scan.c` allows a repeat only at a cut
  or the end.
- [VectorCamp/vectorscan#453](https://github.com/VectorCamp/vectorscan/issues/453)
  (our #62): a misaligned 8-byte load in FDR, undefined behaviour with
  correct results on x86-64 and arm64. Not patched;
  `tools/fuzz/build-libhs.sh` turns UBSan's alignment check off inside libhs.
- [VectorCamp/vectorscan#455](https://github.com/VectorCamp/vectorscan/issues/455)
  (our #66): the static fat runtime is built without `-fPIC`. `configure`
  passes it in `CMAKE_C_FLAGS` and `CMAKE_CXX_FLAGS`.

Found here and not reported upstream:

- (our #124) `prefetch_data()` in `src/runtime.c` computes
  `data + length - 24` for every block scan and stream write, which is
  undefined behaviour when the data pointer is within 24 bytes of address
  zero. R gives every empty vector the data pointer 1, so `src/vectorscan.c`
  (`scan_bytes()`) passes an empty input as a pointer into a static buffer
  instead.

## Checking and updating

`tools/vendor/verify` checks the tree against all of that offline, and the
`vendor` CI workflow runs it. To update Vectorscan, change the manifest row,
re-check that each patch still applies, run `tools/vendor/fetch`, and review
the diff.

The package `configure` script builds this source tree into a local static
`libhs` and links the R extension against it. Set `VECTORSCAN_USE_SYSTEM=true`
to use an externally installed compatible `libhs` during development.
