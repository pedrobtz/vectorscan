# Assurance

How this package meets the shared `assurance.md` rules. CI checks this
file (r-actions `assurance.yml`), so keep the headings and table
columns as they are.

- **Statuses:** a cell is a fact, `gap #<issue>` or `n/a: <reason>`.
- **Written:** 2026-12-25, from the code at `6819d28` (roadmap Stage 0).
  The gaps are closed in roadmap Stages 4a, 4b and 4c; rchk was closed in
  Stage 1. Updated 2026-12-26 by Stage 4a (lifecycle, limits, oracles)
  and Stage 4b (analyzers, alloc-failure, invalid UTF-8, trusted
  serialized databases), by Stage 4c (C tests and mutation, the
  scan-engine fuzzer and its reach), and by Stage 7 on 2026-12-26 (the
  review's fixes: #60's repeats, the oracles of #98 and #112, the CI legs
  of #94 to #96, #101 and #114, the floors of #113, and the rows below
  marked with their issue).
- **Evidence for the kinds:**
  - `compiled`: `src/vectorscan.c`, `src/capture.c`, and the bundled
    Vectorscan and PCRE2 built at install.
  - `untrusted-input`: every scan reads arbitrary input, and
    `hs_read_patterns()` parses rule files. `hs_deserialize()` and
    `hs_load()` take trusted input only (design D9: Vectorscan checks a
    serialized database's header and CRC32C, not its bytecode); damaged
    bytes are still tested, crafted ones are out of scope.
  - `lifecycle`: databases, scratch, streams and PCRE2 patterns are external
    pointers that outlive the call that made them.

## Kinds

`compiled` `untrusted-input` `lifecycle`

## Required checks

`Where` names the workflow file under `.github/workflows/` that runs the
check. Add `(own)` when that workflow is the package's own rather than a
call to r-actions.

| Check         | Status  | Where                                       |
| ------------- | ------- | ------------------------------------------- |
| sanitizers    | done    | native-checks.yaml                          |
| valgrind      | done    | native-checks.yaml                          |
| rchk          | done    | native-checks.yaml                          |
| gctorture     | done    | gctorture.yaml                              |
| analyzers     | done    | native-checks.yaml                          |
| alloc-failure | done    | alloc-failure.yaml                          |
| mutation      | done    | mutation.yaml                               |
| fuzz          | done    | fuzz.yaml                                   |
| fuzz-reach    | done    | fuzz.yaml                                   |

## Boundaries

One row per boundary the package crosses. An oracle knows the answer:

- a conformance suite or test vectors;
- a reference implementation;
- a round trip;
- equivalent inputs compared;
- the bytes the other side received.

"No crash" is not an oracle.

<!-- markdownlint-disable MD013 -->
| Boundary | Oracle | Carried by |
| --- | --- | --- |
| Block-mode matching (verbs) | base R `grepl()` on 500 random strings, any pattern and per pattern (hs_detect()); a naive search for every occurrence of literal patterns, overlapping ones included, over 500 random strings (50 under gctorture) for hs_count(per_pattern = TRUE), hs_match(som = TRUE) and hs_extract() (#98); patterns that share an id: refused where labelled, and hs_detect() and hs_count() equal the distinct-id result and `grepl()` (#74); under ASan, hs_detect(), hs_count(), hs_match() text and hs_extract() against `grepl()` and `gregexpr()` on literal patterns | tests/testthat/test-verbs.R, test-review-r.R; tools/sanitizer-exercise.R |
| Stream mode, chunk boundaries | equivalent inputs: the same single match at every cut of the text | tests/testthat/test-stream.R |
| Stream and vectored repeats of block mode's matches (#60, upstream VectorCamp/vectorscan#452) | block mode: the pinned shapes (`c` or `c$` on `"c"`, vectored and stream; `e$` multi-line on `"e\n"`; `c` or `c\b` cut after `"c"`, with and without an empty chunk; `c` or `bc$` with SOM, copies with different starts) each have exactly the extra row; over 1000 seeded random compiled trials (100 under gctorture; assertions, alternations, MULTILINE, DOTALL, SOM, shared ids, 0 to 4 cuts) every difference is a repeat of an earlier (id, to), within one byte of a cut or the end, from a later call, and the recipes of ?hs_scan_vector, ?hs_stream_scan and ?hs_stream_close give block mode's rows | tests/testthat/test-repeats.R |
| Vectored scan (hs_scan_vector) | equals hs_scan() of the concatenated blocks, on random blocks (empty ones included) and patterns, ids, `from` and `to`; zero blocks (`character()`, `list()`, a list of `raw()`) equal `hs_scan(db, raw())`, with and without a callback (#91) | tests/testthat/test-inputs.R, test-native.R |
| UTF-8 byte offsets and matched text | `gregexpr(fixed = TRUE, useBytes = TRUE)` on 300 random strings of one- to four-byte characters (#112); `charToRaw()` of the UTF-8 encoding; latin1 input, and `"bytes"` input that is valid UTF-8, equal their UTF-8 twins; a slice that is not valid UTF-8 is marked bytes, and its bytes are those of the input (`charToRaw()`, #90) | tests/testthat/test-inputs.R, test-verbs.R, test-utf8.R, test-review-r.R |
| Literal patterns | `grepl(fixed = TRUE)` per pattern on 500 random strings of regex metacharacters (#112); the strings as written (`a.b`, `(x`) | tests/testthat/test-parity-b.R |
| Approximate matching (hs_ext() edit_distance, hamming_distance) | `utils::adist(partial = TRUE)` for edit distance and a naive window of substitutions for Hamming distance, 20 random literal patterns at distance 1 or 2 on 200 random strings (20 under gctorture; #112) | tests/testthat/test-inputs.R |
| Vectorscan serialized database, round trip | same matches, mode (every mode, the three SOM horizons included, then a SOM recompile), ids and flags as the original, through hs_serialize() and hs_save() (#89) | tests/testthat/test-serialize.R, test-review-r.R |
| Vectorscan serialized database, damaged bytes | every truncation and every single-byte change (three values per byte; every tenth under gctorture) is rejected with vectorscan_error_native, or scans as the original does; the same for every truncation and header byte of a `VSCANRDB` file, rejected with vectorscan_error | tests/testthat/test-serialize.R |
| `hs_save()` file (`VSCANRDB`) | round trip, format version 2 (the mode in the header), version 1 still read (#89); a plain Vectorscan file reads the same; damaged version, count and mode rejected with vectorscan_error_file, at every header byte 1 to 20 | tests/testthat/test-serialize.R, test-review-r.R |
| Hyperscan pattern file (`hs_read_patterns()`) | round trip: 300 seeded random rule sets (30 under gctorture; ids with spaces and leading zeros; `/`, `:`, braces, `#` and UTF-8 inside the regex; every flag letter and `O`; `{ext}` keys; comments, blank lines, LF, CRLF and a mix, a byte-order mark) written by a writer from the format's description read back identical; 1000 random byte changes, deletions and insertions (100 under gctorture) parse or raise vectorscan_error_pattern_file or vectorscan_error_file, without a warning (#100); the format's examples and one refusal per malformed form | tests/testthat/test-pattern-file.R, test-parity-b.R |
| Capture groups, one pattern | `utils::strcapture(perl = TRUE)` on a log; `regexec(perl = TRUE)` on random strings | tests/testthat/test-capture.R, test-capture-loop.R |
| Capture groups, rule sets | every rule tried in order with base R alone (`naive()` in helper-capture.R: `regexpr(perl = TRUE)` for the group names and the match, `regexec(perl = TRUE)` for the groups), nothing of the package's (#98), checked by hand on repeated `(?J)` names and `V<k>` collisions; formats with `{,n}`, spaces in braces, `\p`, `\P`, `(*UCP)` and caseless code point escapes over characters from Unicode 9 to 12, which the prefilter must not route (#75); a limit hit on a format against the formats one at a time (#85), which `naive()` cannot model; `(?J)` and `V<k>` collisions against `regexec(perl = TRUE)` (#79) | tests/testthat/test-capture-rules.R, test-review-r.R, test-capture-hardening.R |
| PCRE2 JIT | the interpreter (`jit = FALSE`) on random strings, each JIT pattern asserted JIT, the test skipped with that reason where PCRE2 has no JIT; with VECTORSCAN_EXPECT_JIT=true (R-CMD-check.yaml, build-modes.yaml) `pcre2_info()$jit` and `hs_capture_compile()$jit` must be TRUE, Rtools' PCRE2 on Windows exempt (#95) | tests/testthat/test-capture-hardening.R, test-pcre2.R |
| PCRE2 route (system, vendored, none) | with VECTORSCAN_EXPECT_PCRE2 (build-modes.yaml's pcre2-system, pcre2-vendored, pcre2-none and Windows jobs), `pcre2_info()$source` equals the route the job built; for none, no PCRE2 and hs_capture() raises vectorscan_error_unavailable, and R CMD check passes its examples and vignette (#94) | tests/testthat/test-pcre2.R |
| PCRE2 interpreter over many elements (`jit = FALSE`, `(*NO_JIT)`, JIT-stack retry) | each row's text equals the input's own suffix, on 6000 elements of about 20 KB and under `gctorture2(1)`; `regexec(perl = TRUE)` on mixed input (#72) | tests/testthat/test-capture-interp.R; tools/sanitizer-exercise.R (6000 x 20 KB, both interpreter routes, the retry, rule sets against `regexec()` in order) |
| Callback contract: return value and context (hs_scan, hs_scan_vector, hs_stream_scan, hs_stream_close) | the match count of the same scan without a callback for every non-`TRUE` value, and 1 call for `TRUE` (#84); the context compared with `identical()` (symbol, call, `quote(stop())`, formula, environment, list, expression, NULL; #77) | tests/testthat/test-callbacks.R |
| Conditions raised in callbacks | the conditions the caller's `withCallingHandlers()` records, against those raised, in order and with class (#103); `vectorscan_interrupt` inherits `interrupt`; the same scan rerun gives the no-callback result (#80) | tests/testthat/test-callbacks.R |
| Locale (C against UTF-8) | the same calls of every verb, hs_scan(), hs_scan_vector() and hs_capture() under `withr::with_locale(c(LC_CTYPE = "C"))` equal those in a UTF-8 locale; D8 refuses invalid UTF-8 in both (#82); hs_read_patterns() of a BOM file in both (#93); the whole suite under LC_ALL=C, and shuffled, on build-modes.yaml's pcre2-vendored job (#114) | tests/testthat/test-review-r.R; build-modes.yaml |
| Character classes under HS_FLAG_UTF8 (Boost.ICL with libc++ 22, upstream #420) | `grepl(perl = TRUE)` on `[^A-Za-z]` over letters, digits and non-ASCII | tests/testthat/test-inputs.R |
| Scan engine: block, stream and vectored modes (fuzzed) | equivalent inputs compared: the same matches (ids, end offsets, start offsets under HS_FLAG_SOM_LEFTMOST) from a block scan, a stream scan cut where the input says and a vectored scan of the same pieces, the stream carried across each cut as is or through one of hs_compress_stream() with hs_expand_stream() or hs_reset_and_expand_stream(), hs_copy_stream() and hs_reset_and_copy_stream(), and ended by hs_close_stream() or hs_reset_stream(); for 36 byte and 9 UTF-8 patterns (four of #60's repeated shapes among them), the UTF-8 ones on input vctrsn_utf8_invalid_at() accepts; the only difference allowed is #60's repeat, another copy of a block-mode (id, end) within one byte of a cut or the end, and in a stream from a later call, the first copies in start order being block mode's (-DFUZZ_SCAN_STRICT allows none). Seen failing with a stream cut moved by one byte (-DFUZZ_SCAN_BREAK), and finding #60 at once under -DFUZZ_SCAN_STRICT | tools/fuzz/fuzz_scan.c (fuzz.yaml) |
| R-free core: the UTF-8 check and the match buffers (src/core.c) | a second UTF-8 decoder written from RFC 3629's definition, on every string of 1 and 2 bytes, every 3-byte string with a 3-byte lead (E0 to EF), the edges of every 4-byte form and 50,000 random strings; the growth rule (64, then doubling) and the values put in; a naive search for every occurrence of literal patterns against real scans through vctrsn_matches_handler() | tools/ctest/ctest.c (mutation.yaml) |
| `HS_FLAG_*`, `HS_MODE_*`, `HS_EXT_FLAG_*` against `hs_compile.h` | the values the C compiler saw in `hs_compile.h` (every leg), and the vendored header parsed (source tree), both directions | tests/testthat/test-parity.R |
| Scan input under HS_FLAG_UTF8 (verbs, hs_capture() both paths, hs_scan(), hs_scan_vector(), hs_stream_scan() on strings) | `validUTF8()`: the six forms it rejects and 2000 seeded random byte strings (200 under gctorture), the error's `byte` against the longest valid prefix; every entry point raises vectorscan_error_invalid_utf8 with the right `index` and `byte` for each form (the first and the last under gctorture); after `x[!validUTF8(x)] <- NA` the rest equals a run without the invalid elements; without HS_FLAG_UTF8, `grepl(perl = TRUE, useBytes = TRUE)`; patterns with a leading `(*UTF8)` or `(*UTF)`, alone or after `(*UCP)`, give the same `index` and `byte` as under the flag (#83) | tests/testthat/test-utf8.R, test-review-r.R |
<!-- markdownlint-enable MD013 -->

## Objects

One row per object that outlives the call that made it. "Sequences" is
the test of its out-of-order use (abort then read, use after end, use
after free). The guard columns name the test, or say why the guard
cannot apply.

<!-- markdownlint-disable MD013 -->
| Object | Sequences | Fork | Unwind | Owner |
| --- | --- | --- | --- | --- |
| hs_database (database and scratch external pointers, in an environment) | tests/testthat/test-lifecycle.R (use before compile, recompile then scan, re-entrant scan from a callback then a scan, recompile and serialize from a callback, readRDS() then use); test-callbacks.R (a verb called from a callback on the same database is refused with vectorscan_error_scratch_in_use, then counts right, #99) | n/a: heap memory only, no OS handle, thread or PID-bound state; a forked child scans its own copy | tests/testthat/test-callbacks.R (a scan after a callback error; a callback left by `invokeRestart("abort")` on each entry point, then the same scan, #80); alloc-failure.yaml (tools/alloc-exercise.R: the database scans right after each failed allocation); tests/testthat/test-utf8.R (#56: no match buffer outlives an error raised while it exists); test-review-native.R (vectorscan_error_nomem: no match buffer is left, and the next scan returns all its rows, #80) | n/a: owns both pointers, freed by their finalizers; holds no borrowed pointer |
| hs_stream (stream wrapper, scanned with the scratch of the database snapshot it protects) | tests/testthat/test-stream.R (scan and close after close, database out of scope, recompile then gc() then scan and close; #73: stopped by a callback, then print, scan and close, with and without a callback; #76: a close refused from another stream's callback, then a close; #99: close with a callback that returns; #106: a restored copy prints invalid, then scan and close raise invalid_handle); test-review-native.R (stopped by a match buffer that cannot grow); test-lifecycle.R (readRDS() then use); finalizer of unclosed streams: valgrind's leak check (native-checks.yaml fails on "definitely lost") over test-stream.R's 50 unclosed streams, since no counter sees a stream freed (#98) | n/a: heap memory only, as hs_database | tools/sanitizer-exercise.R (stream callback error, under ASan; streams stopped by `TRUE`, an error and a restart, ten times each, then closed; the #76 sequence); test-callbacks.R (a restart out of a stream scan's callback, then the same scan) | tests/testthat/test-stream.R and tools/sanitizer-exercise.R (#26: the stream keeps a snapshot of its database, so a recompile and gc() leave it on the original's match, ids and offsets) |
| hs_capture_pattern (PCRE2 code external pointer) | tests/testthat/test-lifecycle.R (readRDS() then use, then the original); test-review-r.R (a restored pattern prints invalid, #106) | n/a: heap memory only, as hs_database | the match data and context belong to an external pointer made before them (#72), and the code's pointer is made before `pcre2_compile()` (#81): alloc-failure.yaml (tools/alloc-exercise.R, step `hs_capture, interpreter`); tests/testthat/test-capture-interp.R (`gctorture2(1)`) | n/a: owns its code, freed by its finalizer |
| hs_capture_rules (PCRE2 codes and a Vectorscan prefilter database) | tests/testthat/test-lifecycle.R (readRDS() then use, then the original) | n/a: heap memory only, as hs_database | n/a: as hs_capture_pattern and hs_database | n/a: each part owned by its own finalizer |
<!-- markdownlint-enable MD013 -->

## Limits

One row per limit the package enforces. "Straddled by" is the test of
`limit - 1`, `limit` and `limit + 1` on every path that reaches it.

<!-- markdownlint-disable MD013 -->
| Limit | Unit | Straddled by |
| --- | --- | --- |
| Raw scan input length (hs_scan, hs_scan_vector blocks, hs_stream_scan) | bytes, 2^32 - 1 | tests/testthat/test-inputs.R: the limit lowered to 10, so 9, 10 and 11 bytes on hs_scan, hs_scan_vector blocks and hs_stream_scan, vectorscan_error_input_length on all; 2^32 - 2, 2^32 - 1 and 2^32 bytes, the match in the last byte, on hs_scan, hs_scan_vector and hs_stream_scan with VECTORSCAN_TEST_4GIB=true, which build-modes.yaml's system job sets in the full profile and checks the test ran (#96) |
| hs_load() pattern count against the file size | patterns (8 header bytes each) | tests/testthat/test-serialize.R (the header one byte short, exact, one byte over, for 0, 1 and 3 patterns) |
| PCRE2 match_limit and depth_limit (hs_capture) | PCRE2 match calls; backtracking depth | tests/testthat/test-capture-hardening.R (pcre2test's minimum limits and one below, interpreter and JIT, and a rule set; .Machine$integer.max accepted) |
| hs_ext() offsets (min_offset, max_offset, min_length) | bytes, at most 2^53 | tests/testthat/test-ext.R (2^53 - 1 and 2^53 accepted and reaching Vectorscan unchanged, 2^53 + 2 refused; on `"foo foo"`, `max_offset = 2^32 + 3` keeps both matches and `min_offset = 2^32 + 5` none, where a 32-bit cut would give 3 and 5, #98; NA, NaN and a logical NA refused with vectorscan_error_argument in every field, #99) |
| Integer arguments (ids, flags, mode, match_limit, depth_limit) | R's integer range, plus or minus .Machine$integer.max | tests/testthat/test-review-r.R: "integer arguments outside R's integer range are refused (#78)" and "capture limits outside R's integer range are refused (#78)" (.Machine$integer.max accepted; + 1, 2^31, 1e10, Inf, -Inf refused with vectorscan_error_argument) |
| Verb input length, the element index of the verbs' matches (an int in C) | elements, .Machine$integer.max | tests/testthat/test-review-r.R "the verbs refuse more than .Machine$integer.max elements (#105)": the limit lowered to 2, so 2 and 3 elements; the real limit is not straddled (16 GB of pointers) |
| Callback count (the value a scan with a callback returns, an int in C) | calls, INT_MAX | n/a: reaching it takes 2^31 R calls of the callback, hours of scanning; listed under "Not reachable from R" (#99) |
| Start-of-match horizon (HS_MODE_SOM_HORIZON_SMALL, _MEDIUM) | bytes, 2^16 and 2^32 | tests/testthat/test-stream.R (`_SMALL`: 2^16 - 1, 2^16 and 2^16 + 1 exact, 2^18 NA, in three chunk sizes); `_MEDIUM`'s 2^32 needs a 4 GiB stream and is not straddled |
| Match buffer capacity (vctrsn_matches_t, src/core.c) | matches, R_XLEN_T_MAX from R | tools/ctest/ctest.c: `max` of 1, 63, 64, 65, 100, 128 and 129, filled to `max - 1` and `max`, then `max + 1` fails with `failed` set and the matches kept; R's R_XLEN_T_MAX (2^52 matches) is not straddled; tests/testthat/test-review-native.R: the test hook `vctrsn_test_match_capacity()` caps the next buffer at 1 match, so the second fails, on hs_scan, hs_scan_vector, hs_match and hs_stream_scan (vectorscan_error_nomem, no live buffer, then 3 rows) |
| Compile error message buffer (vctrsn_hs_compile) | bytes, 1023 | n/a: Vectorscan's compile messages are fixed strings well under the buffer, so no message reaches it |
<!-- markdownlint-enable MD013 -->

## Not reachable from R

The C branches no test reaches, and why (#99). tests/testthat/test-review-native.R
tests the ones R can reach.

- `database_addr()`, `scratch_addr()`, `stream_addr()` and
  `pcre2_code_addr()` given something that is not an external pointer:
  only a hand-edited handle environment can do that.
- A NULL scratch with a non-NULL database: the two are restored, and
  cleared, together, and the database is checked first.
- A callback count above `INT_MAX`: it takes 2^31 callback calls.
- Failures of `hs_database_info()`, `hs_database_size()` and
  `hs_serialize_database()`: NULL and damaged databases are refused before
  them. Their nomem path is covered by alloc-failure.yaml.
- "UTF-8 string longer than expected" in src/capture.c: the buffer is
  bounded at 4 bytes per character, and subjects are already UTF-8.
- Non-character subjects in src/utf8.c: every caller checks
  `is.character()` first.
- `HS_UNKNOWN_ERROR` from `hs_close_stream()`.
- The nomem branches of `matches_owner()`, `pcre2_match_owner()` and
  `PCRE2_ERROR_NOMEMORY`: covered by alloc-failure.yaml, not by a test.
- Mutant M16 (the `free()` deleted from `matches_finalizer()`): the arrays
  are allocated and freed in the R-free core.c, so the live counter
  cannot see them. valgrind's "definitely lost" check is what catches it.

## Unverified builds

Built on a CI leg since Stage 7 (#101), full profile only: aarch64 Linux
(R-CMD-check.yaml's `ubuntu-24.04-arm` row) and configure.win's vendored
PCRE2 (build-modes.yaml's `windows-pcre2-vendored` job). Neither had run
when this was written; until a full run is green on them, both are
unverified.
