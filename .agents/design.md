# vectorscan: design

Status: written 2026-12-25 from the package as it stands at 0.0.0.9000
(main at `6819d28`). The package predates the portfolio's RFC process, so
there is no RFC; this file records the design the code already has, and the
decisions taken since. It is the single source of truth for what the
package is and why. The order of work and its exit criteria are in
[roadmap.md](roadmap.md). The capture-group backend has its own record,
[capture-groups.md](capture-groups.md), which this file summarises in
[§3.3](#33-capture-groups).

## 1. Purpose

R's regular-expression engines (TRE and PCRE in base R, ICU in `stringi`,
RE2 in `re2`, Oniguruma in `ore`) match one pattern per pass.
`AhoCorasickTrie` matches many patterns at once, but literals only. Nothing
in the ecosystem compiles thousands of regular expressions into a single
automaton and walks the input once. That is what
[Vectorscan](https://github.com/VectorCamp/vectorscan), the portable fork of
Intel Hyperscan, does, and it maps to work R users do today with an
O(patterns x rows) `grepl()` loop:

- security and log analytics: secret and PII scanning, IOC matching, rule
  sets over log corpora;
- data cleaning at scale: flag every row matching any of 5,000 patterns;
- text mining and bioinformatics: dictionary and motif scanning.

The second job is parsing text into columns. `utils::strcapture()` spends
its time building R objects, not matching (see
[capture-groups.md](capture-groups.md)), so a C loop over PCRE2 that fills
the columns in place is 20 to 27 times faster on a million log lines.

The strategy in one sentence: keep a faithful low-level `hs_*` binding, and
win adoption with a vectorised layer on top of it that reads like base R and
`stringr`.

## 2. Scope

In scope for the package:

- compiling regular expressions and literals into Vectorscan databases, in
  block, vectored and stream mode, with Vectorscan's flags and extended
  parameters;
- scanning raw vectors and character vectors, with match data frames or R
  callbacks;
- serialising databases to bytes and files, and reading them back;
- capture groups into data frames, with PCRE2;
- reading Hyperscan's pattern-file format.

Out of scope: a regex engine of its own, replacing base R's `regexpr()`
family, and Chimera (Hyperscan's PCRE hybrid; measured and not chosen, see
[§3.3](#33-capture-groups)).

Dependency stance: `Imports: methods` only. Vectorscan and PCRE2 are
bundled; Boost headers come from `BH` at build time (`LinkingTo`); `cmake`
is a build-time system requirement.

## 3. API

### 3.1 Low-level interface

A faithful binding of the Hyperscan C API, one R function per C entry
point, with R-shaped inputs and outputs:

- `hs_database(mode)` makes an empty handle; `hs_compile(database,
  expressions, ids, flags, ext, literal)` compiles into it, and
  `hs_compile(expressions)` alone makes a block-mode database;
- `hs_scan()`, `hs_scan_vector()`, `hs_stream_open()`, `hs_stream_scan()`,
  `hs_stream_close()`;
- `hs_info()`, `hs_database_size()`, `hs_stream_size()`, `hs_version()`,
  `hs_available()`;
- `hs_serialize()`, `hs_deserialize()`, `hs_save()`, `hs_load()`
  ([§6](#6-serialised-formats));
- `hs_ext()` for extended parameters, the `HS_FLAG_*` and `HS_MODE_*`
  constants, and `hs_flags()`, which reads flags written as letters or names
  (`"i"`, `"caseless|dotall"`).

Every scan entry point has the same dual return contract: a match data frame
(`id`, `from`, `to`, `flags`) when `callback = NULL`, or the number of
callback invocations, invisibly, when a callback is given. A callback is
called as `callback(id, from, to, flags, context)` and returns a single
`TRUE` to stop the scan; any other value continues it (2026-12-26, #84:
`Rf_asLogical()` let `1`, `"T"` and `c(TRUE, FALSE)` stop it). `context`
reaches the callback as a value and is never evaluated: the R wrapper holds
it, and the C call carries only the four scalars (2026-12-26, #77: a symbol
or call context was evaluated in the global environment). `hs_scan_vector()`
on zero blocks scans them as empty input (2026-12-26, #91: `R_alloc(0)` gave
the NULL array that Vectorscan refuses).

Vectored and stream scans pass on every match Vectorscan reports, including
the repeats of upstream #452 (a match ending at a block or chunk end, or one
byte before a final newline, that the pattern can also reach through `$`,
`\z`, `\Z`, `\b` or `\B`); the package does not de-duplicate, because block
mode itself repeats an (id, to) for patterns that share an id, a SOM copy
with block mode's start can arrive second, and a callback already called
cannot be undone. The help pages give a recipe (2026-12-26, #60).

### 3.2 Vectorised verbs

`hs_detect()`, `hs_count()`, `hs_match()` and `hs_extract()` scan a whole
character vector in one call, in C, reusing one scratch space
(`vctrsn_hs_scan_many`). They take a compiled block-mode database or the
patterns themselves. Given patterns, `hs_match()` and `hs_extract()` compile
with `HS_FLAG_SOM_LEFTMOST`, so that start offsets, and so the matched text,
are known; `som = FALSE` opts out. SOM is added only to rules Vectorscan can
give it: not with SINGLEMATCH, PREFILTER, QUIET or COMBINATION, nor to the
ids a combination's expression names (Vectorscan: "Have SOM flag in
sub-expression") (2026-12-26, #88: the verbs' default must not make valid
rules fail to compile). `hs_detect()` stops each element at its first match.
`NA` elements give `NA` results. Under `HS_FLAG_UTF8` an invalid UTF-8
element fails the call before anything is scanned ([D8](#12-decisions)). The
verbs take at most `.Machine$integer.max` elements
(`vectorscan_error_input_length`) (2026-12-26, #105: the C layer tags
matches with an int index; refusing is cheaper than carrying `R_xlen_t`).

Patterns can be a character vector, optionally named, or a rules data frame
(`pattern`, `id`, `flags`, `name`, `ext`), the form real rule sets arrive
in. `hs_read_patterns()` reads Hyperscan's own pattern files
(`id:/regex/flags{ext}`, as used by `hsbench` and `hscollider`) into such a
data frame. `hs_compile(literal = TRUE)` uses Vectorscan's literal compiler,
so `"a.b"` matches only `"a.b"`.

Patterns may share an id at `hs_compile()`, as in Vectorscan, and `ids`
recycles from length 1. The verbs that report which pattern matched
(`hs_match()`, `hs_extract()`, `per_pattern = TRUE`) refuse such a database
or rules with `vectorscan_error_duplicate_ids` (field `ids`); `hs_detect()`
and `hs_count()` without `per_pattern` answer as with distinct ids
(2026-12-26, #74: Vectorscan reports only the id, so nothing can tell two
such patterns apart). `per_pattern = TRUE` needs the database's pattern ids;
unknown ids are `vectorscan_error_unknown_ids` (2026-12-26, #87: the columns
would otherwise be the ids that happened to match).

### 3.3 Capture groups

`hs_capture(pattern, x, proto)` turns text into a data frame, one row per
element and one column per capture group, and returns the same data frame
as `utils::strcapture(perl = TRUE)`. Columns are named by `proto`, by named
groups, or `V<k>`. `hs_capture_compile()` compiles a pattern once for reuse.

It runs on PCRE2 with JIT, not on Vectorscan: Chimera was 7.5 times slower
when every line matches. With several formats (a named vector), Vectorscan
in prefilter mode routes each element to the formats that can match it, and
PCRE2 captures with the first that does. `match_limit` and `depth_limit`
bound the work on untrusted input; an element that hits a limit gives an
`NA` row and one warning. An element that overflows the JIT stack is retried
in the interpreter. Invalid UTF-8 fails the call, on both paths, before
anything is matched ([D8](#12-decisions)); until Stage 4b it gave an `NA`
row and the warning. Measurements and the backend decision:
[capture-groups.md](capture-groups.md).

A rule set routes through the prefilter only formats that are ASCII and use
no `\p`/`\P`, no `(*UCP)`, no code point escape (`\x{`, `\o{`, `\N{`) and no
brace outside `{n}`, `{n,}`, `{n,m}` (`prefilter_safe()`); the others run
PCRE2 on every remaining element (2026-12-26, #75: Vectorscan's parser and
Unicode tables, older than Unicode 9, are not PCRE2's, so its prefilter is a
superset only of its own reading; PCRE2 compiles without PCRE2_UCP, so
`(*UCP)` is the only way a format turns UCP on). Each element stops at the
first format that matches it or hits a limit on it; a limit hit is an `NA`
row (pattern `NA`) and counts toward the one warning (2026-12-26, #85: after
a limit hit, whether that format matches is unknown, so a later format is
not "the first that matches"). A format the prefilter rules out for an
element is not run, so it cannot hit a limit there.

Within one rule-set format, groups that share a name fill one column from
the first that took part (PCRE2's rule for duplicate names); an unnamed
group whose `V<k>` the format gives to a named group becomes `V<k>.1`
(`make.unique()`) (2026-12-26, #79: no capture may be overwritten by a group
that did not take part). One pattern without groups gives a 0 x 0 data
frame, as `utils::strcapture()` does; a rule set gives `length(x)` rows
(2026-12-26, #107: parity with `strcapture()` is the contract).

## 4. Objects and their lifetimes

- **`hs_database`** is an environment holding the database and scratch
  external pointers, the mode, and the per-pattern ids, flags, expressions
  and names. The environment, rather than a list, is what lets
  `hs_compile(database, ...)` fill a handle in place.
- **The scratch** is one per database, allocated by `hs_compile()` and
  `hs_deserialize()`. A scan from inside a callback on the same database
  fails with `vectorscan_error_scratch_in_use`; the package is not
  thread-shared, so one scratch is enough.
- **`hs_stream`** is an environment holding the stream external pointer and
  a snapshot of its database: a copy of the handle's pointers and metadata
  as they were when the stream was opened. The stream's external pointer
  protects the snapshot, so a stream keeps its database and scratch alive,
  and a later `hs_compile()` on the handle leaves the stream scanning, and
  reporting ids and start offsets, as the database it was opened on
  (2026-12-26, [#26](https://github.com/pedrobtz/vectorscan/issues/26):
  the snapshot needs no state to track, where refusing to recompile a
  handle with open streams would). The stream holds no raw scratch
  pointer; its finalizer closes it without a callback, which reads neither
  the scratch nor the database. A scan that Vectorscan terminated stops the
  stream. A callback returning `TRUE`, raising an error or being interrupted
  terminates it, and so do matches that cannot be kept. A later scan then
  raises `vectorscan_error_scan_terminated`, a close frees the stream
  without reporting matches, and `print()` shows it as stopped. A stream is
  marked closed only when `hs_close_stream()` succeeded, so a refused close
  leaves it open. The state (open, stopped, closed) lives in the C struct,
  and R reads it with `vctrsn_hs_stream_state()`, so a copy restored by
  `readRDS()` reads as invalid (2026-12-26, #73, #76, #106: Vectorscan
  reports nothing more on a terminated stream, and the R-side `closed` flag
  went stale when a close failed and on `readRDS()`).
- **A scan** (`hs_scan()`, `hs_scan_vector()`) uses the same snapshot, so
  a callback that recompiles the handle does not change the scan it is
  called from (2026-12-26, found with #26).
- **`hs_capture_pattern`** and **`hs_capture_rules`** hold PCRE2 code
  external pointers and, for rule sets, a Vectorscan prefilter database.

Every native object is freed by a registered C finalizer, never from R. A
handle restored by `readRDS()` has a `NULL` pointer and errors with "no
longer valid", of class `vectorscan_error_invalid_handle` (2026-12-26,
[#41](https://github.com/pedrobtz/vectorscan/issues/41)). Printing a database
shows its mode, pattern count and size, and reports such a handle as invalid
instead of failing (2026-12-26: printing must be safe on any handle).

## 5. Matching semantics

### 5.1 Offsets

Offsets are zero-based byte offsets into the UTF-8 encoding of the input:
the match is bytes `from + 1` to `to`. Strings are turned into bytes by one
C pre-pass, `vctrsn_prepare_subjects()`, before anything is scanned:
ASCII and UTF-8 strings as they are, `"bytes"` strings as their bytes,
latin1 and other native strings translated with `Rf_translateCharUTF8()`;
under `HS_FLAG_UTF8` it also refuses invalid UTF-8 ([D8](#12-decisions)).
Raw vectors are scanned as they are, embedded NULs included. Vectorscan reports
every end position at which a pattern matches, so `a+` matches three times
in `"aaa"`; `HS_FLAG_SINGLEMATCH` reports each pattern once.

A native string that the session's locale cannot translate to UTF-8
(`iconv(x, "", "UTF-8")` is `NA`: any non-ASCII string in the C locale) is
marked `"bytes"` in R before `vctrsn_prepare_subjects()` and scanned as its
bytes, meeting [D8](#12-decisions) as bytes; in a UTF-8 locale nothing
changes (2026-12-26, #82: translating it would scan `<xx>` escapes, so
offsets were not the input's and invalid UTF-8 passed D8). A translation
that does not give the same bytes back counts as failed too (2026-12-26:
Windows' C locale strips the high bit instead of failing, so `"caf\xc3\xa9"`
translated to `"cafC)"`). A matched slice
is marked UTF-8 only when it is valid UTF-8, else `"bytes"`
(2026-12-26, #90: a slice can end inside a character).

Character offsets for UTF-8 input are not provided in 0.1.0
([§11](#11-after-010)).

### 5.2 Start of match

Vectorscan reports a real start offset only for patterns compiled with
`HS_FLAG_SOM_LEFTMOST`. The handle caches the per-pattern flags so that
`normalize_match_from()` reports `from = NA` for the others, including after
deserialisation. In stream mode a start offset needs one of the
`HS_MODE_SOM_HORIZON_*` modes; a start beyond the horizon is `NA`.
Vectorscan guarantees the start within the horizon (2^16 bytes for
`_SMALL`); past it, a start in an earlier stream write is `NA`, and how far
past depends on the write sizes (2026-12-26,
[#40](https://github.com/pedrobtz/vectorscan/issues/40)). A start offset is
known only when every pattern with the id has `HS_FLAG_SOM_LEFTMOST`
(`som_known()`, R/database.R) (2026-12-26, #74: Vectorscan reports only the
id, so nothing can tell two patterns that share one apart).

### 5.3 Callbacks and unwinding

An R callback runs under `R_ToplevelExec()` inside the C match handler,
which hides the caller's handlers and restarts. The R wrapper keeps what the
callback raises and passes it on once the scan has returned. An error stops
the scan and is re-raised unchanged. Warnings and messages are muffled and
signalled again, in order, so under `options(warn = 2)` a callback's warning
becomes an error after the scan, not during it. An interrupt or a restart
(`abort`) that leaves the callback stops the scan, and is then re-signalled
as a `vectorscan_interrupt` condition (inheriting from `interrupt`),
followed by the `abort` restart, as an interrupt is. An R error outside the
wrapper, which only a failed allocation building the call can cause, takes
the same path after R has printed it. Other conditions and restarts are not
seen from inside the callback (2026-12-26, #80, #103: the caller could not
catch a callback's warnings, and an interrupt became a generic error). No R
error longjmps through Vectorscan's frames: the callback, the allocations
that build its call included, runs under `R_ToplevelExec()`, and the match
handler of a scan without a callback grows `malloc()`ed buffers and stops
the scan with a failure flag when one cannot grow (2026-12-26,
[#29](https://github.com/pedrobtz/vectorscan/issues/29): `R_Realloc()` in
the handler could longjmp through `hs_scan()` and leave the scratch in
use).

Nothing `malloc()`ed is live across an R call that can raise an error
without an owner that frees it (2026-12-26,
[#56](https://github.com/pedrobtz/vectorscan/issues/56)). Match buffers
belong to an external pointer made before them, whose finalizer frees
them if an error (an interrupt, the result's allocation) skips the
explicit free; the database, scratch and stream pointers are made empty
before the native objects exist and filled once they do; memory that
Vectorscan hands back (`hs_database_info()`, `hs_serialize_database()`)
is given to a `free()`-ing external pointer at once; and per-call arrays
come from `R_alloc()`. Input translation and the UTF-8 check run before
any of these exist. PCRE2's match data and match context use PCRE2's own
`malloc()` and belong to an external pointer made, empty, before them.
Nothing PCRE2 allocates comes from `R_alloc()`, and `PCRE2_ERROR_NOMEMORY`
raises `vectorscan_error_nomem`. The PCRE2 code's external pointer is made
before `pcre2_compile()` (2026-12-26, #72: the interpreter allocates its
frame vector lazily inside the match data, and the per-element `vmaxset()`
released it mid-loop; #81: the code leaked if the pointer's allocation
failed).

## 6. Serialised formats

- **`hs_serialize()`** returns exactly Vectorscan's
  `hs_serialize_database()` bytes, readable by any compatible Vectorscan or
  Hyperscan build. The pattern ids and flags, which Vectorscan does not
  store, ride along as the attributes `hs_pattern_ids` and
  `hs_pattern_flags`, and the mode as `hs_mode`.
- **`hs_save()`** writes a tagged file, format version 2: the 8 bytes
  `VSCANRDB`, the version (2), a pattern count `n`, the mode, `n` ids and
  `n` flags (all 4-byte little-endian), then the Vectorscan bytes.
  `hs_load()` reads versions 1 and 2 and plain Vectorscan files, and checks
  the pattern count against the file size before reading. The ids and flags
  carry no checksum: a damaged id or flag is read as written.

A restored mode is taken from the attribute or header only when the database
can have it (its own base mode, or for a stream database STREAM with one
`HS_MODE_SOM_HORIZON_*`); a deserialize attribute that fails this is ignored
(as malformed ids and flags are), and a version 2 header that fails it is
refused with `vectorscan_error_file` (2026-12-26, #89: Vectorscan's info
reports BLOCK, STREAM or VECTORED only, so the horizon was lost and the
restored handle could not take SOM patterns). Names and expressions are
still not stored.

Both readers take trusted input only ([D9](#12-decisions)). Vectorscan
validates the header, version, platform and a CRC32C of the bytes, so
damaged bytes are rejected (tested exhaustively), but not the bytecode, so
crafted bytes that pass those checks are not. `?hs_deserialize` and
`?hs_load` say so, and fuzzing them is out of scope.

## 7. Errors

User-facing errors are conditions of class `vectorscan_error`, raised by
`stop_vectorscan()` with a specific subclass. Native errors carry one class
per Vectorscan error code under `vectorscan_error_native`
(`vectorscan_error_db_mode`, `vectorscan_error_scratch_in_use`, ...), and
compile errors are `vectorscan_error_compile` with the offending
`expression` and the `reason`. A handle whose pointer is gone gives
`vectorscan_error_invalid_handle`, scan input over 2^32 - 1 bytes
`vectorscan_error_input_length` (D7), and invalid UTF-8 matched as UTF-8
`vectorscan_error_invalid_utf8`, with fields `index` and `byte` (D8). See `?vectorscan-errors`.

A pattern PCRE2 rejects is also `vectorscan_error_compile`, with `offset`
(PCRE2's byte offset) beside `expression` and `reason`. A build without
PCRE2 raises `vectorscan_error_unavailable` from `hs_capture()`. Match
buffers or PCRE2 memory that cannot be allocated raise
`vectorscan_error_nomem`. A scan of a stopped stream raises
`vectorscan_error_scan_terminated`. A callback left by an interrupt or a
restart signals `vectorscan_interrupt`, which is a condition, not an error
(2026-12-26, #80).

Argument errors carry `vectorscan_error_argument`, passed explicitly at the
checks (`stop_argument()`), with the specific argument classes (`_mode`,
`_platform`, `_flags`, `_duplicate_ids`, `_unknown_ids`) in front of it;
`stop_vectorscan()` has no default class beyond `vectorscan_error`. File
errors are `vectorscan_error_file` (field `path`), pattern-file errors
`vectorscan_error_pattern_file` (field `line`) (2026-12-26, #109: not every
class-less call was an argument error, so the subclass is not the default;
`hs_load()`'s header errors are now `vectorscan_error_file`, and
`mode_from_info()`'s, an internal invariant, is left plain
`vectorscan_error`).

## 8. Build and native code

- `configure` (and `configure.win`) build the bundled Vectorscan into a
  private static `libhs` with cmake and write `src/Makevars`. On x86-64
  Linux it builds the fat runtime (one build per microarchitecture, chosen
  at run time); elsewhere a single baseline build. Both scripts pass
  `-DCCACHE_FOUND=OFF`, so the vendored CMakeLists.txt does not wrap the
  build in a ccache R does not use (2026-12-26, #121: its cache is in the
  home directory).
- The Vectorscan tree in `src/vendor/vectorscan` is never edited by hand:
  `tools/vendor/fetch` rebuilds it from the pinned release archive and the
  patches in `tools/patches/vectorscan/`, and `tools/vendor/verify` checks
  it. Ragel's parser output is pre-generated, so Ragel is not needed.
- PCRE2 for capture groups is the system's (>= 10.34) when available, else
  a bundled 10.48 with its symbols hidden, so it cannot clash with the PCRE2
  R loads (`VECTORSCAN_PCRE2`).
- `VECTORSCAN_USE_SYSTEM`, `VECTORSCAN_INCLUDE_DIR`, `VECTORSCAN_LIB_DIR`,
  `VECTORSCAN_BOOST_ROOT`, `VECTORSCAN_BUILD_JOBS` and
  `VECTORSCAN_CMAKE_ARGS` tune the build. `VECTORSCAN_ALLOW_STUBS=true`
  builds no-op stubs that error on use, with the class
  `vectorscan_error_unavailable`; it is for wrapper development only.
- `src/core.c` is the R-free core: the UTF-8 check and the match buffers
  the scans collect into, with neither R's nor Vectorscan's headers, so
  that the C tests (`tools/ctest`, under mutation) and the fuzz target
  (`tools/fuzz`) build it without R. `tools/fuzz/build-libhs.sh` builds
  the vendored tree as a static `libhs` for both, as configure does but
  without the fat runtime, at `-O1`, and with Boost from the BH tarball on
  CRAN (Stage 4c, 2026-12-26: the runners have no R).
- The bundled builds run `-jN` from `MAKEFLAGS`, else 2 (D6).
  `VECTORSCAN_BUILD_JOBS` overrides it and must be a positive integer.
  configure logs the number and where it came from (`build jobs: 3
  (MAKEFLAGS)`).

## 9. Platforms

Vectorscan supports x86-64 (SSE4.2 and up), AArch64 (NEON, SVE) and POWER
(ppc64le, VSX). CI builds x86-64 Linux and Windows and arm64 macOS; Intel
macOS is not exercised.

The full CI profile adds arm64 Linux, an `ubuntu-24.04-arm` row of
`R-CMD-check.yaml`. `build-modes.yaml` has a `pcre2-none` job, a Windows job
for `configure.win`'s vendored PCRE2 (full profile only), the 4 GiB straddle
on the system job (full profile only), and the suite shuffled and under
`LC_ALL=C` on the pcre2-vendored job. CI states what it expects with
`VECTORSCAN_EXPECT_PCRE2` (`system`, `vendored`, `none`) and
`VECTORSCAN_EXPECT_JIT` (`true`), which `test-pcre2.R` asserts
(2026-12-26, #94 to #96, #101, #114).

On any other target, Wasm (webR) and 32-bit platforms among them, installing
fails at configure with a message that names the architecture, instead of
building stubs whose every test and example would skip (D4). Stubs stay
available, behind `VECTORSCAN_ALLOW_STUBS`, for development only.

configure reads the architecture from the predefined macros of R's C
compiler (`R CMD config CC`), because `uname -m` names the build machine
when cross-compiling (webR's Emscripten, a 32-bit toolchain); `uname -m` is
the fallback when the compiler names none it knows. `configure` accepts
`x86_64`, `aarch64` and `ppc64le`; `configure.win` accepts `x86_64` only,
as Windows on ARM is deferred ([§11](#11-after-010)). A system `libhs`
(`VECTORSCAN_USE_SYSTEM`) is not checked: whoever built it has answered
the question. Decided in Stage 1 (2026-12-25), so that a cross-compiled
build is judged by its target.

## 10. Oracles

The reference each boundary is compared with, chosen here so that tests
know the answer rather than only run the code. `.agents/assurance.md`
records which tests carry them, and the gaps.

<!-- markdownlint-disable MD013 -->
| Boundary | Oracle |
| --- | --- |
| Block-mode matching | base R `grepl()` on random strings and patterns of a small alphabet, per pattern, and a naive search for every occurrence of literal patterns for counts, matches and extraction |
| Stream mode | the same match whatever the chunk boundary |
| Stream and vectored repeats (#60) | block mode: pinned shapes with exactly the extra row, and a random differential in which every difference is a repeat at a cut or the end, from a later call, that the documented recipes remove |
| Vectored mode | a block scan of the concatenated blocks |
| UTF-8 offsets | `charToRaw()` of the UTF-8 encoding, and `gregexpr(useBytes = TRUE)` on random UTF-8 |
| Approximate matching (`edit_distance`, `hamming_distance`) | `utils::adist(partial = TRUE)`; a naive window of substitutions |
| Literal patterns | `grepl(fixed = TRUE)` |
| Upstream #420 (libc++ 22+ with Boost before 1.92) | `[^A-Za-z]` does not match `"a"` under `HS_FLAG_UTF8` |
| Serialised databases | round trip (same matches); damaged bytes rejected exhaustively |
| `hs_save()` files | round trip; header fields straddled |
| Hyperscan pattern files | the format's specification examples (`hsbench`, `hscollider`), and a round trip through a writer of random rule files, with random byte changes raising only the parser's classes |
| Capture groups | `utils::strcapture(perl = TRUE)`, `regexec(perl = TRUE)`, every rule tried in order with base R alone, JIT against the interpreter |
| Invalid UTF-8 under `HS_FLAG_UTF8` | `validUTF8()` |
| The UTF-8 check in C (`src/core.c`) | a second decoder written from RFC 3629's definition |
| The scan engine, fuzzed | block, stream (cut where the input says) and vectored scans of the same input give the same matches. Deliberate difference: stream and vectored mode may report a match of block mode's again, and the harness allows that copy only where #60 puts it: the same id and end as a block match, an end within one byte of a cut or the end of the input, and in a stream from a later call than the first copy; under SOM the first copies in start order must be block mode's. `-DFUZZ_SCAN_STRICT` allows none ([#60](https://github.com/pedrobtz/vectorscan/issues/60), upstream [VectorCamp/vectorscan#452](https://github.com/VectorCamp/vectorscan/issues/452); 2026-12-26: the repeat needs neither HS_FLAG_MULTILINE nor a newline, so the old tolerance was both too wide and too narrow) |
<!-- markdownlint-enable MD013 -->

## 11. After 0.1.0

Planned for 0.2.0 or later, and kept here so they are not lost:

- character-offset conversion for UTF-8 input ([§5.1](#51-offsets));
- performance and scale: scratch cloning and parallel scans, scanning files
  and connections in bounded memory (`hs_scan_file()`), caching compiled
  rule sets, a second benchmark article against `stringi` and `re2`,
  profiling-led micro-optimisation;
- ecosystem: use-case articles (secrets and PII, IOC feeds, dictionaries
  and motifs), `data.table`/`dplyr`/`arrow` examples, contributing guide and
  issue templates, announcement;
- CRAN: build-time tuning for CRAN's machines, a CI cache of the compiled
  `libhs`, and the CRAN checklist (D2);
- Windows arm64 and Wasm support ([§9](#9-platforms)).

## 12. Decisions

- **D1 (2026-09-26).** Vendor Vectorscan and build it at install time, with
  pre-generated Ragel output and `BH` for Boost, so installation needs only
  cmake. Tarball 1.25 MB.
- **D2 (2026-12-25).** r-universe first. 0.1.0 goes to
  `pedrobtz.r-universe.dev`; CRAN is deferred, not dropped, and its
  build-time work moves after 0.1.0 ([§11](#11-after-010)).
- **D3 (2026-09-26).** Capture groups run on PCRE2 with JIT, with
  Vectorscan as the prefilter for rule sets; Chimera is not used.
- **D4 (2026-12-25).** Architecture policy: configure fails on unsupported
  targets with a clear message; stubs only with `VECTORSCAN_ALLOW_STUBS`
  ([§9](#9-platforms)). The stub build's error gets a condition class.
- **D5 (2026-12-25).** Update the bundled Vectorscan to 5.4.14
  ([#19](https://github.com/pedrobtz/vectorscan/issues/19)) with
  `LinkingTo: BH (>= 1.93.0-1)`, because libc++ 22 and later with Boost
  before 1.92 miscompile negated classes under UTF-8 (upstream #420). Drop
  patch 0003 if upstream #412 covers it. Keep patch 0005 (the vermicelli
  tail over-read), now reported upstream as
  [VectorCamp/vectorscan#451](https://github.com/VectorCamp/vectorscan/issues/451).
  Done in Stage 2 (2026-12-26): 5.4.14 contains #412, so 0003 is dropped;
  #451 is still open and 5.4.14's vermicelli tail is unchanged, so 0005
  stays, with 0001, 0002, 0004, 0006 and 0007, all applying cleanly.
- **D6 (2026-12-25).** The bundled build takes its parallelism from `-jN`
  in `MAKEFLAGS`, as R's own make does, default 2. `VECTORSCAN_BUILD_JOBS`
  stays as an explicit override (Stage 1, 2026-12-25: CI sets it, and an
  installer who sets it means it).
- **D7 (2026-12-25).** Raw inputs are limited by Vectorscan's `unsigned
  int` lengths (2^32 - 1 bytes). Longer inputs must be refused, not
  truncated ([#36](https://github.com/pedrobtz/vectorscan/issues/36)).
  Done in Stage 4a (2026-12-26): refused in R with
  `vectorscan_error_input_length`, telling the user to scan longer input
  in stream mode; a callback count past `INT_MAX` is returned as a double.
- **D8 (2026-12-26).** Invalid UTF-8 matched as UTF-8 is refused with a
  classed error, not given `NA`
  ([#35](https://github.com/pedrobtz/vectorscan/issues/35); maintainer
  decision on an expert recommendation: Vectorscan's results are undefined
  there and already visibly wrong, and an `NA` would hide data loss). The
  error is `vectorscan_error_invalid_utf8`, with `index` (every invalid
  element) and `byte` (the 1-based position of the first invalid byte of
  the first), and its message names the one-line repairs: `x[!validUTF8(x)]
  <- NA`, `iconv(x, "UTF-8", "UTF-8", sub = "byte")`, or compiling without
  `HS_FLAG_UTF8`. It applies to `hs_detect()`, `hs_count()`, `hs_match()`
  and `hs_extract()` when a pattern has `HS_FLAG_UTF8` or the flags are
  unknown; to `hs_capture()` always, on both paths, replacing the `NA` row
  and warning (the match and depth limits keep theirs); and to `hs_scan()`,
  `hs_scan_vector()` and `hs_stream_scan()` given strings. Raw vectors are
  not checked. Valid means `validUTF8()`'s rule (RFC 3629). latin1 is
  translated first, ASCII skips the check (`Rf_charIsASCII()`), and
  `"bytes"` strings are scanned as their bytes. No opt-out argument in
  0.1.0. It is a C pre-pass that runs before any buffer is allocated,
  which also fixes #56.
  - Amendment (2026-12-26, #83): a pattern whose leading verbs include
    `(*UTF8)` or `(*UTF)` counts as `HS_FLAG_UTF8` for the check;
    `hs_compile()` ORs `HS_FLAG_UTF8` into the handle's cached
    `pattern_flags` for it (not for `literal = TRUE`). Reason: Vectorscan
    matches it as UTF-8, and the cached flags ride through `hs_serialize()`
    and `hs_save()`, so the check survives a round trip.
- **D9 (2026-12-26).** Serialized databases (`hs_deserialize()`,
  `hs_load()`) are trusted input only, amending [§6](#6-serialised-formats)
  ([#31](https://github.com/pedrobtz/vectorscan/issues/31); maintainer
  decision on an expert recommendation). Intel Hyperscan now documents
  this, and Vectorscan 5.4.14 checks only the header and a CRC32C, so a
  fuzzer would find bytecode bugs the package cannot fix. The
  damaged-bytes test (#34) stays; the deserialize fuzz harness is out of
  scope, and fuzzing covers the scan engine instead (roadmap Stage 4c).

## 13. Open questions

None. What the verbs do with invalid UTF-8 under `HS_FLAG_UTF8`
([#35](https://github.com/pedrobtz/vectorscan/issues/35)) was settled in
Stage 4b as [D8](#12-decisions).
