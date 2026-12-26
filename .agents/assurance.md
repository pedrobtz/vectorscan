# Assurance

How this package meets the shared `assurance.md` rules. CI checks this
file (r-actions `assurance.yml`), so keep the headings and table
columns as they are.

- **Statuses:** a cell is a fact, `gap #<issue>` or `n/a: <reason>`.
- **Written:** 2026-12-25, from the code at `6819d28` (roadmap Stage 0).
  The gaps are closed in roadmap Stages 4a, 4b and 4c; rchk was closed in
  Stage 1. Updated 2026-12-26 by Stage 4a (lifecycle, limits, oracles)
  and Stage 4b (analyzers, alloc-failure, invalid UTF-8, trusted
  serialized databases), and by Stage 4c (C tests and mutation, the
  scan-engine fuzzer and its reach).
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
| Block-mode matching (verbs) | base R `grepl()` on 500 random strings, any pattern and per pattern | tests/testthat/test-verbs.R |
| Stream mode, chunk boundaries | equivalent inputs: the same single match at every cut of the text | tests/testthat/test-stream.R |
| Vectored scan (hs_scan_vector) | equals hs_scan() of the concatenated blocks, on random blocks (empty ones included) and patterns, ids, `from` and `to` | tests/testthat/test-inputs.R |
| UTF-8 byte offsets and matched text | `charToRaw()` of the UTF-8 encoding; latin1 input, and `"bytes"` input that is valid UTF-8, equal their UTF-8 twins | tests/testthat/test-inputs.R, test-verbs.R, test-utf8.R |
| Literal patterns | the strings as written, with regex metacharacters (`a.b`, `(x`) | tests/testthat/test-parity-b.R |
| Vectorscan serialized database, round trip | same matches, mode and SOM offsets as the original | tests/testthat/test-serialize.R |
| Vectorscan serialized database, damaged bytes | every truncation and every single-byte change (three values per byte) is rejected with vectorscan_error_native, or scans as the original does; the same for every truncation and header byte of a `VSCANRDB` file, rejected with vectorscan_error | tests/testthat/test-serialize.R |
| `hs_save()` file (`VSCANRDB`) | round trip; a plain Vectorscan file reads the same; damaged version and count rejected | tests/testthat/test-serialize.R |
| Hyperscan pattern file (`hs_read_patterns()`) | the format's examples (ids, `/` inside the regex, flags, `{ext}`, CRLF) and one refusal per malformed form | tests/testthat/test-parity-b.R |
| Capture groups, one pattern | `utils::strcapture(perl = TRUE)` on a log; `regexec(perl = TRUE)` on random strings | tests/testthat/test-capture.R, test-capture-loop.R |
| Capture groups, rule sets | every rule tried in order with `regexec(perl = TRUE)` | tests/testthat/test-capture-rules.R |
| PCRE2 JIT | the interpreter (`jit = FALSE`) on random strings | tests/testthat/test-capture-hardening.R |
| Character classes under HS_FLAG_UTF8 (Boost.ICL with libc++ 22, upstream #420) | `grepl(perl = TRUE)` on `[^A-Za-z]` over letters, digits and non-ASCII | tests/testthat/test-inputs.R |
| Scan engine: block, stream and vectored modes (fuzzed) | equivalent inputs compared: the same matches (ids, end offsets, start offsets under HS_FLAG_SOM_LEFTMOST) from a block scan, a stream scan cut where the input says and a vectored scan of the same pieces, the stream carried across each cut as is or through one of hs_compress_stream() with hs_expand_stream() or hs_reset_and_expand_stream(), hs_copy_stream() and hs_reset_and_copy_stream(), and ended by hs_close_stream() or hs_reset_stream(); for 32 byte and 9 UTF-8 patterns, the UTF-8 ones on input vctrsn_utf8_invalid_at() accepts; repeats of a HS_FLAG_MULTILINE match are dropped first (#60). Seen failing with a stream cut moved by one byte (-DFUZZ_SCAN_BREAK) | tools/fuzz/fuzz_scan.c (fuzz.yaml) |
| R-free core: the UTF-8 check and the match buffers (src/core.c) | a second UTF-8 decoder written from RFC 3629's definition, on every string of 1 and 2 bytes, every 3-byte string with a 3-byte lead (E0 to EF), the edges of every 4-byte form and 50,000 random strings; the growth rule (64, then doubling) and the values put in; a naive search for every occurrence of literal patterns against real scans through vctrsn_matches_handler() | tools/ctest/ctest.c (mutation.yaml) |
| `HS_FLAG_*`, `HS_MODE_*`, `HS_EXT_FLAG_*` against `hs_compile.h` | the values the C compiler saw in `hs_compile.h` (every leg), and the vendored header parsed (source tree), both directions | tests/testthat/test-parity.R |
| Scan input under HS_FLAG_UTF8 (verbs, hs_capture() both paths, hs_scan(), hs_scan_vector(), hs_stream_scan() on strings) | `validUTF8()`: the six forms it rejects and 2000 seeded random byte strings, the error's `byte` against the longest valid prefix; every entry point raises vectorscan_error_invalid_utf8 with the right `index` and `byte`; after `x[!validUTF8(x)] <- NA` the rest equals a run without the invalid elements; without HS_FLAG_UTF8, `grepl(perl = TRUE, useBytes = TRUE)` | tests/testthat/test-utf8.R |
<!-- markdownlint-enable MD013 -->

## Objects

One row per object that outlives the call that made it. "Sequences" is
the test of its out-of-order use (abort then read, use after end, use
after free). The guard columns name the test, or say why the guard
cannot apply.

<!-- markdownlint-disable MD013 -->
| Object | Sequences | Fork | Unwind | Owner |
| --- | --- | --- | --- | --- |
| hs_database (database and scratch external pointers, in an environment) | tests/testthat/test-lifecycle.R (use before compile, recompile then scan, re-entrant scan from a callback then a scan, recompile and serialize from a callback, readRDS() then use) | n/a: heap memory only, no OS handle, thread or PID-bound state; a forked child scans its own copy | tests/testthat/test-callbacks.R (a scan after a callback error); alloc-failure.yaml (tools/alloc-exercise.R: the database scans right after each failed allocation); tests/testthat/test-utf8.R (#56: no match buffer outlives an error raised while it exists) | n/a: owns both pointers, freed by their finalizers; holds no borrowed pointer |
| hs_stream (stream wrapper, scanned with the scratch of the database snapshot it protects) | tests/testthat/test-stream.R (scan and close after close, database out of scope, finalizer of unclosed streams, recompile then gc() then scan and close); test-lifecycle.R (readRDS() then use) | n/a: heap memory only, as hs_database | tools/sanitizer-exercise.R (stream callback error, under ASan) | tests/testthat/test-stream.R and tools/sanitizer-exercise.R (#26: the stream keeps a snapshot of its database, so a recompile and gc() leave it on the original's match, ids and offsets) |
| hs_capture_pattern (PCRE2 code external pointer) | tests/testthat/test-lifecycle.R (readRDS() then use, then the original) | n/a: heap memory only, as hs_database | n/a: PCRE2's per-call memory comes from R_alloc(), which R reclaims on an error or interrupt | n/a: owns its code, freed by its finalizer |
| hs_capture_rules (PCRE2 codes and a Vectorscan prefilter database) | tests/testthat/test-lifecycle.R (readRDS() then use, then the original) | n/a: heap memory only, as hs_database | n/a: as hs_capture_pattern and hs_database | n/a: each part owned by its own finalizer |
<!-- markdownlint-enable MD013 -->

## Limits

One row per limit the package enforces. "Straddled by" is the test of
`limit - 1`, `limit` and `limit + 1` on every path that reaches it.

<!-- markdownlint-disable MD013 -->
| Limit | Unit | Straddled by |
| --- | --- | --- |
| Raw scan input length (hs_scan, hs_scan_vector blocks, hs_stream_scan) | bytes, 2^32 - 1 | tests/testthat/test-inputs.R: the limit lowered to 10, so 9, 10 and 11 bytes on hs_scan, hs_scan_vector blocks and hs_stream_scan, vectorscan_error_input_length on all; 2^32 - 2, 2^32 - 1 and 2^32 bytes with VECTORSCAN_TEST_4GIB=true (4 GiB of memory, run by hand) |
| hs_load() pattern count against the file size | patterns (8 header bytes each) | tests/testthat/test-serialize.R (the header one byte short, exact, one byte over, for 0, 1 and 3 patterns) |
| PCRE2 match_limit and depth_limit (hs_capture) | PCRE2 match calls; backtracking depth | tests/testthat/test-capture-hardening.R (pcre2test's minimum limits and one below, interpreter and JIT, and a rule set; .Machine$integer.max accepted) |
| hs_ext() offsets (min_offset, max_offset, min_length) | bytes, at most 2^53 | tests/testthat/test-ext.R (2^53 - 1 and 2^53 accepted and reaching Vectorscan unchanged, 2^53 + 2 refused) |
| Start-of-match horizon (HS_MODE_SOM_HORIZON_SMALL, _MEDIUM) | bytes, 2^16 and 2^32 | tests/testthat/test-stream.R (`_SMALL`: 2^16 - 1, 2^16 and 2^16 + 1 exact, 2^18 NA, in three chunk sizes); `_MEDIUM`'s 2^32 needs a 4 GiB stream and is not straddled |
| Match buffer capacity (vctrsn_matches_t, src/core.c) | matches, R_XLEN_T_MAX from R | tools/ctest/ctest.c: `max` of 1, 63, 64, 65, 100, 128 and 129, filled to `max - 1` and `max`, then `max + 1` fails with `failed` set and the matches kept; R's R_XLEN_T_MAX (2^52 matches) is not straddled |
| Compile error message buffer (vctrsn_hs_compile) | bytes, 1023 | n/a: Vectorscan's compile messages are fixed strings well under the buffer, so no message reaches it |
<!-- markdownlint-enable MD013 -->
