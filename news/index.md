# Changelog

## vectorscan 0.1.0

First release. The entries below record the changes made while it was
developed.

- [`hs_capture()`](https://pedrobtz.github.io/vectorscan/reference/hs_capture.md)
  no longer puts PCRE2’s internal data in place of captured text when
  the interpreter runs over many elements: with `jit = FALSE`, with a
  `(*NO_JIT)` pattern, or for elements retried after JIT’s stack limit
  ([\#72](https://github.com/pedrobtz/vectorscan/issues/72)).

- A stream whose scan was stopped, whether by a callback returning
  `TRUE`, an error, an interrupt, or matches that could not be kept, now
  refuses later scans with `vectorscan_error_scan_terminated`.
  [`hs_stream_close()`](https://pedrobtz.github.io/vectorscan/reference/hs_stream_close.md)
  frees it and returns no matches, and
  [`print()`](https://rdrr.io/r/base/print.html) shows it as stopped
  ([\#73](https://github.com/pedrobtz/vectorscan/issues/73)).

- [`hs_match()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md),
  [`hs_extract()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)
  and `per_pattern = TRUE` refuse a database or rules in which patterns
  share an id, with an error of class `vectorscan_error_duplicate_ids`
  naming the ids: Vectorscan reports only the id, so the result could
  not say which pattern matched.
  [`hs_compile()`](https://pedrobtz.github.io/vectorscan/reference/hs_compile.md)
  still allows shared ids, and `ids` recycles from length 1
  ([\#74](https://github.com/pedrobtz/vectorscan/issues/74)).

- A rule set in
  [`hs_capture()`](https://pedrobtz.github.io/vectorscan/reference/hs_capture.md)
  routes through Vectorscan’s prefilter only the formats Vectorscan
  reads as PCRE2 does (ASCII, no `\p`/`\P`, no `(*UCP)`, no code point
  escape, no `{,n}` or spaces inside braces); the others are tried on
  every element, so the prefilter no longer hides matches
  ([\#75](https://github.com/pedrobtz/vectorscan/issues/75)).

- A failed
  [`hs_stream_close()`](https://pedrobtz.github.io/vectorscan/reference/hs_stream_close.md),
  such as one called from a callback on the same database
  (`vectorscan_error_scratch_in_use`), now leaves the stream open. A
  later close frees it and reports its end-of-stream matches
  ([\#76](https://github.com/pedrobtz/vectorscan/issues/76)).

- `context` in
  [`hs_scan()`](https://pedrobtz.github.io/vectorscan/reference/hs_scan.md),
  [`hs_scan_vector()`](https://pedrobtz.github.io/vectorscan/reference/hs_scan_vector.md),
  [`hs_stream_scan()`](https://pedrobtz.github.io/vectorscan/reference/hs_stream_scan.md)
  and
  [`hs_stream_close()`](https://pedrobtz.github.io/vectorscan/reference/hs_stream_close.md)
  now reaches the callback as the value given. A symbol or a call is no
  longer evaluated
  ([\#77](https://github.com/pedrobtz/vectorscan/issues/77)).

- Integer arguments (`ids`, `flags`, `mode`, `match_limit`,
  `depth_limit`) outside R’s integer range are refused with
  `vectorscan_error_argument` instead of becoming `NA`
  ([\#78](https://github.com/pedrobtz/vectorscan/issues/78)).

- In a rule set, groups of one format that share a name (`(?J)`) fill
  one column from the group that took part, and an unnamed group no
  longer shares a column with a group its format names `V<k>` (it
  becomes `V<k>.1`)
  ([\#79](https://github.com/pedrobtz/vectorscan/issues/79)).

- Errors from the C layer now have classes. A pattern PCRE2 rejects
  raises `vectorscan_error_compile`, with fields `offset` and `reason`.
  A build without PCRE2 raises `vectorscan_error_unavailable`. Running
  out of memory while collecting matches raises
  `vectorscan_error_nomem`. An interrupt or a restart that leaves a
  callback is signaled as `vectorscan_interrupt`, which inherits from
  `interrupt`, instead of as a generic error
  ([\#80](https://github.com/pedrobtz/vectorscan/issues/80)).

- [`hs_save()`](https://pedrobtz.github.io/vectorscan/reference/hs_save.md),
  [`hs_load()`](https://pedrobtz.github.io/vectorscan/reference/hs_load.md)
  and
  [`hs_read_patterns()`](https://pedrobtz.github.io/vectorscan/reference/hs_read_patterns.md)
  raise `vectorscan_error_file`, with the path, when a file cannot be
  read or written; a `"bytes"` capture pattern is refused with
  `vectorscan_error_argument`; a pattern file with a line that is not
  valid UTF-8 or an out-of-range `{ext}` value raises
  `vectorscan_error_pattern_file` with the line number (field `line`).
  `?vectorscan-errors` lists every class
  ([\#80](https://github.com/pedrobtz/vectorscan/issues/80)).

- In a locale that cannot translate a native string (the C locale, say),
  the verbs,
  [`hs_capture()`](https://pedrobtz.github.io/vectorscan/reference/hs_capture.md)
  and the low-level scans scan it as its bytes, as a `"bytes"` string,
  instead of scanning `<xx>` escapes or, on Windows, the string with its
  high bits stripped; offsets are the input’s bytes again and invalid
  UTF-8 meets the UTF-8 check
  ([\#82](https://github.com/pedrobtz/vectorscan/issues/82)).

- A pattern that turns UTF-8 on with a leading `(*UTF8)` or `(*UTF)` is
  checked for invalid UTF-8 input as one compiled with `HS_FLAG_UTF8` is
  ([\#83](https://github.com/pedrobtz/vectorscan/issues/83)).

- Only a single `TRUE` returned by a callback stops a scan. `1`,
  `"TRUE"`, `c(TRUE, FALSE)` and every other value let it continue
  ([\#84](https://github.com/pedrobtz/vectorscan/issues/84)).

- A rule set stops at the first format that matches or hits a limit: an
  element that hits `match_limit` or `depth_limit` gets an `NA` row and
  counts toward the warning, instead of being passed on to later formats
  ([\#85](https://github.com/pedrobtz/vectorscan/issues/85)).

- A rules data frame’s `name` column gives the same labels in every
  session (whole numbers written out in full, factors as their labels;
  other types refused), and a factor `flags` column is read as its
  labels ([\#86](https://github.com/pedrobtz/vectorscan/issues/86)).

- `per_pattern = TRUE` on a database whose pattern ids are unknown is
  refused with `vectorscan_error_unknown_ids`, which says how to keep
  them ([\#87](https://github.com/pedrobtz/vectorscan/issues/87)).

- Given patterns,
  [`hs_match()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)
  and
  [`hs_extract()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)
  add `HS_FLAG_SOM_LEFTMOST` only to rules Vectorscan can give it (not
  with `HS_FLAG_SINGLEMATCH`, `HS_FLAG_PREFILTER`, `HS_FLAG_QUIET`,
  `HS_FLAG_COMBINATION`, nor a combination’s sub-expressions); those
  report `from` and `match` `NA` instead of failing to compile
  ([\#88](https://github.com/pedrobtz/vectorscan/issues/88)).

- [`hs_serialize()`](https://pedrobtz.github.io/vectorscan/reference/hs_serialize.md)
  attaches the mode as `hs_mode`, and
  [`hs_save()`](https://pedrobtz.github.io/vectorscan/reference/hs_save.md)
  writes it (file format version 2; version 1 files still load), so a
  stream database keeps its start-of-match horizon;
  [`?hs_save`](https://pedrobtz.github.io/vectorscan/reference/hs_save.md)
  says that ids, flags and mode are kept and names and expressions are
  not ([\#89](https://github.com/pedrobtz/vectorscan/issues/89)).

- A matched string from
  [`hs_match()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)
  or
  [`hs_extract()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)
  is marked UTF-8 only when it is valid UTF-8, otherwise `"bytes"`
  ([\#90](https://github.com/pedrobtz/vectorscan/issues/90)).

- [`hs_scan_vector()`](https://pedrobtz.github.io/vectorscan/reference/hs_scan_vector.md)
  on zero blocks
  ([`character()`](https://rdrr.io/r/base/character.html),
  [`list()`](https://rdrr.io/r/base/list.html)) now scans them as empty
  input instead of failing
  ([\#91](https://github.com/pedrobtz/vectorscan/issues/91)).

- `som`, `per_pattern`, `jit` and `literal` must be `TRUE` or `FALSE`
  ([\#92](https://github.com/pedrobtz/vectorscan/issues/92)).

- [`hs_read_patterns()`](https://pedrobtz.github.io/vectorscan/reference/hs_read_patterns.md)
  reads the file as UTF-8 and drops a leading byte-order mark in any
  locale ([\#93](https://github.com/pedrobtz/vectorscan/issues/93)).

- The
  [`hs_capture()`](https://pedrobtz.github.io/vectorscan/reference/hs_capture.md)
  examples and the Get started vignette’s capture chunk run only in a
  build with PCRE2, so `R CMD check` of a build without it
  (`VECTORSCAN_PCRE2=none`) passes
  ([\#94](https://github.com/pedrobtz/vectorscan/issues/94)).

- [`?hs_scan_vector`](https://pedrobtz.github.io/vectorscan/reference/hs_scan_vector.md),
  [`?hs_stream_scan`](https://pedrobtz.github.io/vectorscan/reference/hs_stream_scan.md)
  and
  [`?hs_stream_close`](https://pedrobtz.github.io/vectorscan/reference/hs_stream_close.md)
  have a “Repeated matches” section. Vectorscan can report a match of
  block mode’s again in vectored mode, by the next stream scan, or at
  close, when the pattern can also end there through `$`, `\z`, `\Z`,
  `\b` or `\B` (upstream VectorCamp/vectorscan#452). The package passes
  the copies on as Vectorscan reports them, to callbacks too, and the
  sections give a recipe for block mode’s rows
  ([\#60](https://github.com/pedrobtz/vectorscan/issues/60)).

- Warnings and messages raised by a callback are signaled again, in
  order, after the scan.
  [`suppressWarnings()`](https://rdrr.io/r/base/warning.html),
  [`withCallingHandlers()`](https://rdrr.io/r/base/conditions.html) and
  similar wrappers around the scan now see them; before, the caller’s
  handlers missed them
  ([\#103](https://github.com/pedrobtz/vectorscan/issues/103)).

- [`?hs_capture`](https://pedrobtz.github.io/vectorscan/reference/hs_capture.md)
  says what `match_limit` and `depth_limit` bound, and that they do not
  bound PCRE2’s memory
  ([\#104](https://github.com/pedrobtz/vectorscan/issues/104)).

- The verbs refuse a character vector longer than `.Machine$integer.max`
  elements with `vectorscan_error_input_length`
  ([\#105](https://github.com/pedrobtz/vectorscan/issues/105)).

- [`print()`](https://rdrr.io/r/base/print.html) reports a stream, a
  `hs_capture_pattern` or a `hs_capture_rules` restored by
  [`readRDS()`](https://rdrr.io/r/base/readRDS.html) as invalid instead
  of as open or usable
  ([\#106](https://github.com/pedrobtz/vectorscan/issues/106)).

- [`?hs_capture`](https://pedrobtz.github.io/vectorscan/reference/hs_capture.md)
  says that one pattern without groups gives a 0 x 0 data frame, as
  [`utils::strcapture()`](https://rdrr.io/r/utils/strcapture.html) does
  ([\#107](https://github.com/pedrobtz/vectorscan/issues/107)), and
  documents
  [`hs_capture_compile()`](https://pedrobtz.github.io/vectorscan/reference/hs_capture.md)’s
  return;
  [`?hs_compile`](https://pedrobtz.github.io/vectorscan/reference/hs_compile.md),
  [`?hs_database`](https://pedrobtz.github.io/vectorscan/reference/hs_database.md)
  and
  [`?hs_ext`](https://pedrobtz.github.io/vectorscan/reference/hs_ext.md)
  document the `ext` column, recycling, SOM horizons and
  [`hs_ext()`](https://pedrobtz.github.io/vectorscan/reference/hs_ext.md)’s
  return ([\#108](https://github.com/pedrobtz/vectorscan/issues/108)).

- Scanning an empty raw vector (`hs_scan(db, raw())`, an empty block or
  stream chunk) no longer hands Vectorscan R’s placeholder pointer for
  empty vectors, from which Vectorscan computed an address that wrapped
  around: undefined behavior
  ([\#124](https://github.com/pedrobtz/vectorscan/issues/124)).

- When an allocation fails in
  [`hs_compile()`](https://pedrobtz.github.io/vectorscan/reference/hs_compile.md),
  the error is R’s out-of-memory error: the leading `(*UTF8)` verbs are
  no longer read with R’s TRE regular expressions, which stopped on an
  assertion or crashed
  ([\#125](https://github.com/pedrobtz/vectorscan/issues/125)).

- The bundled Vectorscan build no longer wraps itself in a `ccache` it
  finds on `PATH`, which wrote its cache in the home directory
  ([\#121](https://github.com/pedrobtz/vectorscan/issues/121)).

- Argument errors have the class `vectorscan_error_argument`, with
  `vectorscan_error_mode`, `_platform`, `_flags`, `_duplicate_ids` and
  `_unknown_ids` in front of it where they apply
  ([\#109](https://github.com/pedrobtz/vectorscan/issues/109)).

- Invalid UTF-8 matched as UTF-8 is now an error of class
  `vectorscan_error_invalid_utf8`, raised before anything is scanned,
  with the fields `index` (every invalid element) and `byte` (the first
  bad byte of the first). It applies to
  [`hs_detect()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md),
  [`hs_count()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md),
  [`hs_match()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)
  and
  [`hs_extract()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)
  when a pattern has `HS_FLAG_UTF8` (or a deserialized database’s flags
  are unknown), to the strings given to
  [`hs_scan()`](https://pedrobtz.github.io/vectorscan/reference/hs_scan.md),
  [`hs_scan_vector()`](https://pedrobtz.github.io/vectorscan/reference/hs_scan_vector.md)
  and
  [`hs_stream_scan()`](https://pedrobtz.github.io/vectorscan/reference/hs_stream_scan.md),
  and to
  [`hs_capture()`](https://pedrobtz.github.io/vectorscan/reference/hs_capture.md)
  always, where such an element used to give an `NA` row and a warning.
  Vectorscan’s results on such input are undefined. The message shows
  how to make the elements `NA` or repair them. Raw vectors are not
  checked ([\#35](https://github.com/pedrobtz/vectorscan/issues/35)).

- Strings marked `"bytes"` are scanned as their bytes. A verb given one
  used to fail with an unclassed translation error and leak the scan’s
  match buffers
  ([\#56](https://github.com/pedrobtz/vectorscan/issues/56)).

- An allocation failure while a scan collects its matches no longer
  longjmps through Vectorscan, which left the database’s scratch in use
  for every later scan, and nothing the C layer allocates leaks when an
  error or an interrupt cuts a call short
  ([\#29](https://github.com/pedrobtz/vectorscan/issues/29),
  [\#56](https://github.com/pedrobtz/vectorscan/issues/56)).

- [`hs_deserialize()`](https://pedrobtz.github.io/vectorscan/reference/hs_deserialize.md)
  reads the database’s mode without a regular expression, and fails if
  it cannot, instead of returning a database of mode `NA` when R’s regex
  engine ran out of memory
  ([\#59](https://github.com/pedrobtz/vectorscan/issues/59)).

- [`?hs_deserialize`](https://pedrobtz.github.io/vectorscan/reference/hs_deserialize.md)
  and
  [`?hs_load`](https://pedrobtz.github.io/vectorscan/reference/hs_load.md)
  say that serialized databases are trusted input only: Vectorscan
  checks their header and checksum, not their bytecode.

- A stream opened before its database was recompiled now keeps scanning
  with the database it was opened on. It used to be handed the new
  database’s scratch, lose its matches silently, and after a garbage
  collection read the freed database
  ([\#26](https://github.com/pedrobtz/vectorscan/issues/26)). Likewise,
  a callback that recompiles the database no longer changes the scan
  that called it.

- A raw block or stream chunk of 4 GiB or more is refused with
  `vectorscan_error_input_length` instead of being truncated modulo 2^32
  ([\#36](https://github.com/pedrobtz/vectorscan/issues/36)).

- A handle restored by
  [`readRDS()`](https://rdrr.io/r/base/readRDS.html) gives an error of
  class `vectorscan_error_invalid_handle`
  ([\#41](https://github.com/pedrobtz/vectorscan/issues/41)).

- [`hs_load()`](https://pedrobtz.github.io/vectorscan/reference/hs_load.md)
  reports a file cut inside its header as truncated, and a version that
  reads as `NA` as unsupported
  ([\#37](https://github.com/pedrobtz/vectorscan/issues/37)).

- Printing a database shows the number of patterns and its size in bytes
  as well as its mode, and says when a handle restored from another
  session is no longer valid.

- The Get started vignette is rewritten around
  [`hs_detect()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md),
  [`hs_count()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md),
  [`hs_match()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md),
  [`hs_extract()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)
  and
  [`hs_capture()`](https://pedrobtz.github.io/vectorscan/reference/hs_capture.md),
  with the low-level interface at the end.

- The bundled Vectorscan is updated to 5.4.14, built against Boost from
  `BH (>= 1.93.0-1)`. With libc++ 22 or later and an older Boost, a
  negated class such as `[^A-Za-z]` under `HS_FLAG_UTF8` matched letters
  (VectorCamp/vectorscan#420). The fat-runtime build-script fix the
  package carried is now upstream; the vermicelli tail over-read fix is
  still a local patch (VectorCamp/vectorscan#451).

- Installing on an architecture Vectorscan does not support (Wasm,
  32-bit x86 or ARM, big-endian POWER, Windows on ARM) now fails at
  configure with a message naming the architecture, instead of building
  a package whose every scan errors. `VECTORSCAN_ALLOW_STUBS=true` still
  builds the stubs, for wrapper development.

- The bundled Vectorscan and PCRE2 builds take their parallelism from
  the `-jN` in `MAKEFLAGS`, as R’s own make does, default 2.
  `VECTORSCAN_BUILD_JOBS` still overrides it, and must be a positive
  integer.

- On Windows, the headers the bundled builds generate are left with LF
  line endings, so R CMD check no longer notes them.

- The package installs with a compiler that does not build
  position-independent code by default, such as Fedora’s GCC. The
  bundled Vectorscan’s fat runtime was built without `-fPIC` and failed
  to link ([\#66](https://github.com/pedrobtz/vectorscan/issues/66)).

- In a stub build, every native call fails with the class
  `vectorscan_error_unavailable`.

- An error raised inside a match callback now reaches the caller
  unchanged, with its own class and message; it used to become a generic
  “R callback failed” error.

- Errors from the Vectorscan library carry a class per error code
  (`vectorscan_error_db_mode`, `vectorscan_error_scratch_in_use`, …)
  under `vectorscan_error_native`, and compile errors are
  `vectorscan_error_compile` with the offending `expression` and the
  `reason`. See `?vectorscan-errors`.

- New `HS_MODE_SOM_HORIZON_LARGE`, `_MEDIUM` and `_SMALL`, needed for
  start offsets (`HS_FLAG_SOM_LEFTMOST`) in stream mode; a start beyond
  the horizon is `NA`.

- New
  [`hs_version()`](https://pedrobtz.github.io/vectorscan/reference/hs_available.md)
  and
  [`hs_stream_size()`](https://pedrobtz.github.io/vectorscan/reference/hs_stream_size.md).

- `hs_compile(literal = TRUE)` compiles plain strings instead of regular
  expressions (Vectorscan’s literal compiler): `"a.b"` matches only
  `"a.b"`.

- Flags can be written as letters or names: `flags = "i"`,
  `"caseless|dotall"`, also in a rules data frame’s `flags` column.
  [`hs_flags()`](https://pedrobtz.github.io/vectorscan/reference/hs_flags.md)
  does the conversion.

- New
  [`hs_read_patterns()`](https://pedrobtz.github.io/vectorscan/reference/hs_read_patterns.md)
  reads Hyperscan’s pattern files (`id:/regex/flags{ext}`, as used by
  `hsbench` and `hscollider`) into a rules data frame, with an `ext`
  list column for extended parameters. Rules data frames now take such
  an `ext` column.

- [`hs_ext()`](https://pedrobtz.github.io/vectorscan/reference/hs_ext.md)
  keeps offsets beyond R’s integer range, up to 2^53, instead of turning
  them into `NA`.

- New
  [`hs_capture()`](https://pedrobtz.github.io/vectorscan/reference/hs_capture.md)
  turns text into a data frame with one regular expression: one row per
  element, one column per capture group, named after named groups or
  typed by a `proto` as in
  [`utils::strcapture()`](https://rdrr.io/r/utils/strcapture.html). It
  returns the same data frame as `strcapture(perl = TRUE)` about 20-27
  times faster on a million log lines, by matching with PCRE2 (with JIT)
  and filling the columns in C.
  [`hs_capture_compile()`](https://pedrobtz.github.io/vectorscan/reference/hs_capture.md)
  compiles a pattern once for reuse. See the “Parsing logs” article.

- [`hs_capture()`](https://pedrobtz.github.io/vectorscan/reference/hs_capture.md)
  also takes several formats, for input that mixes them: each element is
  captured by the first format that matches, with a `pattern` column and
  the union of group columns by name. Vectorscan routes each element to
  the formats that can match it (prefilter mode), so PCRE2 runs only
  there: 2.7 times faster than trying 20 formats in order on a million
  lines.

- [`hs_capture()`](https://pedrobtz.github.io/vectorscan/reference/hs_capture.md)
  gains `match_limit` and `depth_limit`, so a pathological line on
  untrusted input gives an `NA` row and a warning instead of a runaway
  match; warnings now name PCRE2’s error. An element that overflows the
  just-in-time compiler’s stack is retried in the interpreter, and
  `hs_capture_compile(jit = FALSE)` runs the interpreter throughout.

- PCRE2 is now part of the build, for
  [`hs_capture()`](https://pedrobtz.github.io/vectorscan/reference/hs_capture.md):
  a system PCRE2 (\>= 10.34) when available, else a bundled PCRE2 10.48
  compiled with its symbols hidden so it cannot clash with the PCRE2 R
  itself loads. `VECTORSCAN_PCRE2` selects the route.

- New vectorized verbs scan a whole character vector in one call:
  [`hs_detect()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)
  (like [`grepl()`](https://rdrr.io/r/base/grep.html) for many
  patterns),
  [`hs_count()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md),
  [`hs_match()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)
  (a data frame of every match with its pattern, offsets and text) and
  [`hs_extract()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md).
  They take a compiled block-mode database or the patterns themselves;
  given patterns,
  [`hs_match()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)
  and
  [`hs_extract()`](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md)
  turn on start-of-match offsets automatically.

- [`hs_compile()`](https://pedrobtz.github.io/vectorscan/reference/hs_compile.md)
  accepts named patterns and rules data frames (`pattern`, `id`,
  `flags`, `name`), and `hs_compile(patterns)` without a database
  returns a new block-mode database.

- Initial package implementation with native bindings for compiling
  databases, block scanning, vectored scanning, streaming, database
  metadata, and database serialization.

- The package now vendors the Vectorscan source and builds the native
  library from source by default during configuration.

- That update includes Vectorscan 5.4.13, which fixed a stack buffer
  overflow in `rvermicelliDoubleExecReal()`, an AVX-512 scanning bug,
  SVE accelerator bugs, an integer overflow, a wrong page-size
  assumption on Apple Silicon, and compiler errors with clang 21 and GCC
  15/16. Invalid character classes are a compile error.

- Compile errors now report Vectorscan’s message correctly; it was read
  after being freed.

- [`hs_deserialize()`](https://pedrobtz.github.io/vectorscan/reference/hs_deserialize.md)
  and
  [`hs_load()`](https://pedrobtz.github.io/vectorscan/reference/hs_load.md)
  now restore the database mode and the per-pattern flags, so a restored
  database reports matches exactly like the original (`from` stays `NA`
  for patterns compiled without `HS_FLAG_SOM_LEFTMOST`; it used to come
  back as `0`).
  [`hs_serialize()`](https://pedrobtz.github.io/vectorscan/reference/hs_serialize.md)
  still returns plain Vectorscan bytes, with the pattern ids and flags
  attached as attributes.
  [`hs_save()`](https://pedrobtz.github.io/vectorscan/reference/hs_save.md)
  now writes a small tagged header (`VSCANRDB`) with that metadata
  before the bytes;
  [`hs_load()`](https://pedrobtz.github.io/vectorscan/reference/hs_load.md)
  reads both this format and plain Vectorscan files.

- `VECTORSCAN_USE_SYSTEM=true` without a system `libhs` now fails at
  configure, as the bundled build does, instead of silently building
  runtime stubs; set `VECTORSCAN_ALLOW_STUBS=true` to get the stubs.

- Fixed a read past the end of the input in the bundled Vectorscan
  (`vermicelliExec`), hit when a scan ends inside a run of a repeated
  character, for example `foo.*bar` over a chunk of `x`s in streaming
  mode. It could crash R if the input ended at a page boundary.

- On Windows and Intel macOS the bundled library is now built for
  x86-64-v2 (SSE4.2); x86-64 Linux keeps per-CPU dispatch. Linux
  distributions that install libraries to `lib64` (Fedora, RHEL,
  openSUSE) now build correctly.
