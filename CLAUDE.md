# CLAUDE.md

<!-- markdownlint-disable-next-line MD013 -->
This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Shared conventions

<!-- r-skills: shared-rules -->

The portfolio's shared rules (`workflow`, `r-package`, `ci`, `native-code`,
`correctness`, `assurance`) come from the
[r-skills](https://github.com/pedrobtz/r-skills) plugin's `rules/`, loaded at
session start because of the marker above. Never copy them here. Where this
file and a shared rule disagree, this file wins for this package. Cloud
sessions do not load the plugin and run without them.

## What this is

`vectorscan` binds [Vectorscan](https://github.com/VectorCamp/vectorscan)
(the portable fork of Intel Hyperscan) for multi-pattern regex matching
over large text, and parses text into data frames with PCRE2
(`hs_capture()`). It has a faithful low-level `hs_*` layer and vectorised
verbs (`hs_detect()`, `hs_count()`, `hs_match()`, `hs_extract()`) on top.
Vectorscan and PCRE2 are bundled and built at install; `Imports: methods`
only.

[`.agents/design.md`](.agents/design.md) is the specification and outranks
this file; [`.agents/roadmap.md`](.agents/roadmap.md) orders the work to
0.1.0, and [`.agents/assurance.md`](.agents/assurance.md) records what
checks what.

## Current state

As of 2026-12-26: everything in the design's §3 works and is tested; the
version is 0.1.0, not yet tagged and not yet on r-universe or CRAN. The
Review stage (#49) fixed the critical review's findings (#72 to #119; the
deferred ones are under "After 0.1.0" in the roadmap). 0.1.0 goes to
r-universe first, CRAN later. configure refuses architectures
Vectorscan does not support (design §9).

## Versions and dependents

The current version's parent issue is
[#18](https://github.com/pedrobtz/vectorscan/issues/18) (`v0.1.0`).
Sibling packages that depend on this one: none.

## Commands

```sh
air format .                        # format R code (air, not styler)
Rscript tools/sanitizer-exercise.R  # the error and unwind paths, base R only
sh tools/ci/configure-test.sh       # configure's arch check and -j, faked
sh tools/ci/ragel-test.sh           # the build without Ragel (cmake, make)
tools/vendor/verify                 # the vendored tree against its manifest
tools/vendor/fetch                  # rebuild the vendored tree (network, Ragel)
tools/fuzz/build-libhs.sh /tmp/hs   # static libhs without R (CC, CFLAGS)
make -C tools/ctest HS_OUT=/tmp/hs  # the C tests of src/core.c
```

The fuzz target is built as r-actions' `fuzz.yml` builds it (the
command is in a run's summary); `-DFUZZ_SCAN_BREAK` moves a stream cut by
one byte, which it must report within seconds.

The bundled build dominates every install (minutes). For R-only work,
`VECTORSCAN_USE_SYSTEM=true` links an installed `libhs` instead.

## Architecture

Two layers, bridged by `.Call`:

- **R (`R/`)** holds the API and all input validation; native code assumes
  validated inputs, so keep checks in R. `database.R` makes the
  environment-based `hs_database` handle (`ptr`, `scratch`, `mode`,
  `pattern_ids`, `pattern_flags`, `patterns`, `pattern_names`) and
  `hs_compile()` fills it. `scan.R` and `stream.R` are the low-level scans,
  `verbs.R` the vectorised verbs, `capture.R` the PCRE2 capture layer,
  `serialize.R` the byte and file formats, `patterns.R` Hyperscan pattern
  files, `flags.R` and `constants.R` the flags, `errors.R` the conditions.
- **C (`src/`)** is a thin wrapper. `vectorscan.c` is compiled with
  `HAVE_HS` (real bindings) or without it (every entry point a stub that
  errors). `core.c` is the R-free core (the UTF-8 check and the match
  buffers), built without R by `tools/ctest` and `tools/fuzz`.
  `capture.c` is the PCRE2 loop. `init.c` registers the
  `vctrsn_*` entry points and must match the `.Call()` names in R.
  `link.cpp` only forces the C++ linker.
- **Build.** `configure` / `configure.win` build `libhs` with cmake and
  write `src/Makevars`, which is generated: edit the configure scripts.
  `cleanup` removes the outputs. The environment variables are in the
  design's §8 and the README.

## Invariants that are easy to break

- **Start offsets need `HS_FLAG_SOM_LEFTMOST`.** `normalize_match_from()`
  uses the cached `pattern_ids` / `pattern_flags` to report `from = NA` for
  patterns without it. That is why the handle caches flags, and why
  `hs_serialize()` attaches them as attributes; dropping them makes `from`
  come back as `0`.
- **The `HS_*` constants in `constants.R` mirror `hs.h`.** Change both
  sides when updating Vectorscan or adding a flag.
- **No R error may longjmp through Vectorscan's frames.** Callbacks, and
  the allocations that build their call, run under `R_ToplevelExec()`,
  and the R wrapper re-raises their error after the scan. Anything else
  in a match handler must not call the R API: the match buffers are
  `malloc()`ed and a failed growth sets a flag (#29). Warnings and messages
  a callback raises are muffled and re-signalled in order after the scan,
  an interrupt leaving a callback becomes `vectorscan_interrupt`, and only
  a single `TRUE` stops a scan.
- **A stream's state lives in the C struct.** Open, stopped or closed, read
  with `vctrsn_hs_stream_state()`: a terminated scan leaves the stream
  stopped, and it is marked closed only when `hs_close_stream()` succeeded.
- **Nothing `malloc()`ed is live across an R call without an owner.**
  Match buffers belong to an external pointer made before them
  (`matches_owner()`), native objects go into external pointers made
  empty first, and input is translated and checked for UTF-8 in a
  pre-pass (`vctrsn_prepare_subjects()`, src/utf8.c) before any buffer
  exists (#56, design §5.3).
- **Invalid UTF-8 never reaches a UTF-8 database.** Every entry point that
  takes strings goes through `vctrsn_prepare_subjects()` with the check
  from `utf8_check()` (design D8); raw vectors are not checked.
- **Native objects are freed by their finalizers only.** Database,
  scratch, stream and PCRE2 pointers are external pointers with C
  finalizers; never free them from R. A stream's pointer protects a
  snapshot of its database (`snapshot_database()`), not the handle, so a
  recompile cannot free what the stream scans with (#26). Scans use the
  same snapshot.
- **The fat runtime needs `-fPIC` from configure.** Vectorscan builds its
  static fat-runtime objects with `POSITION_INDEPENDENT_CODE FALSE`, so
  `CMAKE_POSITION_INDEPENDENT_CODE` does not reach them; only a compiler
  that defaults to PIE hides it. `tools/ci/configure-test.sh` asserts the
  flag (#66, upstream VectorCamp/vectorscan#455).
- **No build rule writes a pre-generated parser source.** Two targets use
  each one and nothing orders them, so a parallel make runs such a rule
  twice at once and the build fails at random (#70). Patch 0008 copies them
  at configure time; `tools/ci/ragel-test.sh` asserts it.
- **Nothing generated is left under `src/` with CRLF endings.** The bundled
  builds' install directories stay under `src/vendor` after an install, and
  CMake writes `hs_version.h` and `pcre2.h` with CRLF on Windows, which
  R CMD check notes. `configure.win` converts them;
  `tools/ci/configure-test.sh` asserts it.
- **`src/core.c` includes neither R's headers nor Vectorscan's.** The C
  tests and the fuzz target compile it without R; anything that needs
  either belongs in `vectorscan.c` or `utf8.c`.
- **User-facing errors go through `stop_vectorscan()`** with a specific
  `class` (`vectorscan_error_mode`, ...), never bare `stop()`; native
  errors are raised by R functions so they carry a class per error code.

## Testing

- Tests and examples gate native scanning on `hs_available()`, so a stub
  build passes; guard new native tests with `skip_if_not(hs_available())`.
  The capture tests skip without PCRE2.
- The oracles are base R: `grepl()` for the verbs, `utils::strcapture()`
  and `regexec(perl = TRUE)` for capture groups, the PCRE2 interpreter for
  its JIT, round trips for serialisation. `.agents/assurance.md` lists
  them and the gaps.
- `tests/testthat.R` runs the suite only when testthat is installed: the
  `nosuggests` leg (Fedora GCC, CRAN's fedora-gcc toolchain) checks the
  package without its Suggests.
- `tools/sanitizer-exercise.R` is run by the ASan containers rather than
  testthat: it uses base R only.
- File-level definitions go in helper files (`tests/testthat/helper-*.R`);
  build-modes.yaml runs the suite shuffled and under `LC_ALL=C`.
- A property test takes its number of random cases from
  `property_trials(n)`, and an exhaustive one its positions from
  `property_positions(n)`. Both give a tenth under gctorture, whose
  pull-request run holds the whole suite to 10 minutes.

## Continuous integration

Shared r-actions callers: `R-CMD-check.yaml` (with a Windows R-devel row
and the `nosuggests` and `nold` legs in the full profile),
`native-checks.yaml` (sanitizers, valgrind, lto, rchk, cran-special),
`gctorture.yaml` (wide step under a 10-minute budget on pull
requests; step 100 daily at 04:52 UTC and on dispatch), `coverage.yaml`
(pinned to a commit, as it holds a write token), `assurance.yaml`,
`vendor.yaml`, `vendor-upstream.yaml`, `pkgdown.yaml`, `alloc-failure.yaml`,
`fuzz.yaml` (`tools/fuzz/fuzz_scan.c`: block, stream and vectored scans
must agree, with repeats allowed only where #60 puts them; 30 seconds on
pull requests, half an hour weekly and on dispatch, with a `reach-floor`
over the scan-time sources) and `mutation.yaml` (Mull over `src/core.c`
under `tools/ctest`; weekly, on dispatch, and on pull requests that touch
what it reads). Each check builds `libhs`, so R-CMD-check, the sanitizers,
gctorture and pkgdown pass `VECTORSCAN_BUILD_JOBS=4`.

The package's own workflow is `build-modes.yaml`: the system-`libhs`,
stub, `pcre2-none` and two PCRE2 builds that R-CMD-check does not reach, a
Windows job for configure.win's vendored PCRE2 (full profile only), and
`tools/ci/configure-test.sh`, gated through `changes.yml`. CI states the
PCRE2 it expects with `VECTORSCAN_EXPECT_PCRE2` and `VECTORSCAN_EXPECT_JIT`,
which `test-pcre2.R` asserts. It uses plain r-lib steps because the
system job needs apt packages.

The weekly runs are on Saturdays from 04:22 to 05:07 UTC, five minutes
apart, in the package's slot (gctorture's daily run takes 04:52).
Roadmap Stages 1 and 2 are `full`, because they change the vendored
build.

## Vendored native code

- **Vectorscan 5.4.14** (BSD-3-Clause) in `src/vendor/vectorscan`, pinned
  by tag, commit and archive checksum in `tools/vendor/manifest.tsv`, and
  built against Boost from `BH (>= 1.93.0-1)` (upstream #420: libc++ 22
  with an older Boost miscompiles negated classes under UTF-8). Patches in
  `tools/patches/vectorscan/`: 0001 Ragel optional, 0002 HS flags in the
  fat runtime, 0004 drop diagnostic pragmas, 0005 vermicelli tail
  over-read (reported upstream as VectorCamp/vectorscan#451), 0006 gough
  SOM slots through a pointer, 0007 GCC 16's `-Warray-bounds` off for
  `ng_width.cpp` only, 0008 the pre-generated parser sources copied at
  configure time (#70). 0003 (`build_wrapper.sh` without `rev`) went
  upstream in 5.4.14 as #412 and was dropped. Each explains itself in its
  header.
- **PCRE2 10.48** (BSD-3-Clause) in `src/vendor/pcre2`, a fallback when no
  system PCRE2 is found, built with hidden symbols.
- Never edit either tree by hand: `tools/vendor/verify` (the `vendor`
  workflow) fails on anything `tools/vendor/fetch` did not produce. Add a
  patch, list it in the manifest and `inst/COPYRIGHTS`, and re-run
  `tools/vendor/fetch`. See `src/vendor/README.md`.
- **Reported upstream, worked around here** (details in
  `src/vendor/README.md`): VectorCamp/vectorscan#451 (#4, patch 0005),
  #452 (#60, repeated matches passed through and documented; the fuzzer
  allows them at a cut or the end only), #453 (#62, alignment check off in
  the fuzzed libhs) and #455 (#66, `-fPIC` from configure).
