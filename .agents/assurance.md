# Assurance

How this package meets the shared `assurance.md` rules. CI checks this
file (r-actions `assurance.yml`), so keep the headings and table
columns as they are.

- **Statuses:** a cell is a fact, `gap #<issue>` or `n/a: <reason>`.
- **Written:** 2026-12-25, from the code at `6819d28` (roadmap Stage 0).
  The gaps are closed in roadmap Stage 4; rchk was closed in Stage 1.
- **Evidence for the kinds:**
  - `compiled`: `src/vectorscan.c`, `src/capture.c`, and the bundled
    Vectorscan and PCRE2 built at install.
  - `untrusted-input`: `hs_deserialize()` and `hs_load()` read bytes the
    package did not produce; `hs_read_patterns()` parses rule files; every
    scan reads arbitrary input.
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
| analyzers     | gap #28 | not called yet                              |
| alloc-failure | gap #29 | not called yet                              |
| mutation      | gap #30 | no C tests outside R yet                    |
| fuzz          | gap #31 | no harness yet                              |
| fuzz-reach    | gap #32 | follows fuzz                                |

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
| Vectored scan (hs_scan_vector) | equals hs_scan() of the concatenated blocks, on random blocks and patterns | gap #33 |
| UTF-8 byte offsets and matched text | `charToRaw()` of the UTF-8 encoding; latin1 input equals its UTF-8 form | tests/testthat/test-inputs.R, test-verbs.R |
| Literal patterns | the strings as written, with regex metacharacters (`a.b`, `(x`) | tests/testthat/test-parity-b.R |
| Vectorscan serialized database, round trip | same matches, mode and SOM offsets as the original | tests/testthat/test-serialize.R |
| Vectorscan serialized database, damaged bytes | every truncation and every single-byte change is rejected with vectorscan_error_native, or scans as the original does | gap #34 |
| `hs_save()` file (`VSCANRDB`) | round trip; a plain Vectorscan file reads the same; damaged version and count rejected | tests/testthat/test-serialize.R |
| Hyperscan pattern file (`hs_read_patterns()`) | the format's examples (ids, `/` inside the regex, flags, `{ext}`, CRLF) and one refusal per malformed form | tests/testthat/test-parity-b.R |
| Capture groups, one pattern | `utils::strcapture(perl = TRUE)` on a log; `regexec(perl = TRUE)` on random strings | tests/testthat/test-capture.R, test-capture-loop.R |
| Capture groups, rule sets | every rule tried in order with `regexec(perl = TRUE)` | tests/testthat/test-capture-rules.R |
| PCRE2 JIT | the interpreter (`jit = FALSE`) on random strings | tests/testthat/test-capture-hardening.R |
| Character classes under HS_FLAG_UTF8 (Boost.ICL with libc++ 22, upstream #420) | `grepl(perl = TRUE)` on `[^A-Za-z]` over letters, digits and non-ASCII | tests/testthat/test-inputs.R |
| `HS_FLAG_*`, `HS_MODE_*`, `HS_EXT_FLAG_*` against `hs_compile.h` | the values the C compiler saw in `hs_compile.h` (every leg), and the vendored header parsed (source tree), both directions | tests/testthat/test-parity.R |
| Scan input under HS_FLAG_UTF8 (verbs, rule-set prefilter) | invalid UTF-8 elements are refused or skipped before Vectorscan sees them, compared with validUTF8() | gap #35 |
<!-- markdownlint-enable MD013 -->

## Objects

One row per object that outlives the call that made it. "Sequences" is
the test of its out-of-order use (abort then read, use after end, use
after free). The guard columns name the test, or say why the guard
cannot apply.

<!-- markdownlint-disable MD013 -->
| Object | Sequences | Fork | Unwind | Owner |
| --- | --- | --- | --- | --- |
| hs_database (database and scratch external pointers, in an environment) | gap #41 | n/a: heap memory only, no OS handle, thread or PID-bound state; a forked child scans its own copy | tests/testthat/test-callbacks.R (a scan after a callback error); allocation failure is #29 | n/a: owns both pointers, freed by their finalizers; holds no borrowed pointer |
| hs_stream (stream wrapper, borrowing the database's scratch) | tests/testthat/test-stream.R (scan and close after close, database out of scope, finalizer of unclosed streams) | n/a: heap memory only, as hs_database | tools/sanitizer-exercise.R (stream callback error, under ASan) | gap #26 |
| hs_capture_pattern (PCRE2 code external pointer) | gap #41 | n/a: heap memory only, as hs_database | n/a: PCRE2's per-call memory comes from R_alloc(), which R reclaims on an error or interrupt | n/a: owns its code, freed by its finalizer |
| hs_capture_rules (PCRE2 codes and a Vectorscan prefilter database) | gap #41 | n/a: heap memory only, as hs_database | n/a: as hs_capture_pattern and hs_database | n/a: each part owned by its own finalizer |
<!-- markdownlint-enable MD013 -->

## Limits

One row per limit the package enforces. "Straddled by" is the test of
`limit - 1`, `limit` and `limit + 1` on every path that reaches it.

<!-- markdownlint-disable MD013 -->
| Limit | Unit | Straddled by |
| --- | --- | --- |
| Raw scan input length (hs_scan, hs_scan_vector blocks, hs_stream_scan) | bytes, 2^32 - 1 | gap #36 |
| hs_load() pattern count against the file size | patterns (8 header bytes each) | gap #37 |
| PCRE2 match_limit and depth_limit (hs_capture) | PCRE2 match calls; backtracking depth | gap #38 |
| hs_ext() offsets (min_offset, max_offset, min_length) | bytes, at most 2^53 | gap #39 |
| Start-of-match horizon (HS_MODE_SOM_HORIZON_SMALL, _MEDIUM) | bytes, 2^16 and 2^32 | gap #40 |
| Compile error message buffer (vctrsn_hs_compile) | bytes, 1023 | n/a: Vectorscan's compile messages are fixed strings well under the buffer, so no message reaches it |
<!-- markdownlint-enable MD013 -->
