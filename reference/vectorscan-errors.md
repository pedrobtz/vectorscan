# Errors raised by vectorscan

Every error the package raises is a condition of class
`vectorscan_error`, so `tryCatch(..., vectorscan_error = ...)` catches
them all. More specific classes sit in front of it:

## Details

- `vectorscan_error_argument`: an argument is not what the function
  takes (the wrong type, length or range, a missing value, an integer
  outside R's integer range, `TRUE` or `FALSE` expected). Some argument
  errors carry a more specific class in front of this one:

  - `vectorscan_error_mode`: a `mode` without exactly one of the base
    modes, or a database of the wrong mode for the call;

  - `vectorscan_error_platform`: `platform` given to
    [`hs_database()`](https://pedrobtz.github.io/vectorscan/reference/hs_database.md);

  - `vectorscan_error_flags`: an unknown flag letter or name in
    [`hs_flags()`](https://pedrobtz.github.io/vectorscan/reference/hs_flags.md);

  - `vectorscan_error_duplicate_ids`: patterns that share an id where
    the result needs to tell them apart (a verb's `pattern` labels or
    `per_pattern` columns), with field `ids` (the repeated ids);

  - `vectorscan_error_unknown_ids`: `per_pattern = TRUE` on a database
    whose pattern ids are unknown (deserialized without them).

- `vectorscan_error_compile`: a pattern did not compile. The condition
  has fields `expression` (the zero-based index of the offending
  pattern) and `reason` (the library's message). Errors from PCRE2
  ([`hs_capture()`](https://pedrobtz.github.io/vectorscan/reference/hs_capture.md))
  also have `offset`, PCRE2's zero-based byte offset in the pattern.

- `vectorscan_error_native`: any other error returned by the Vectorscan
  library, with fields `code` and `operation`, and one class per error
  code: `vectorscan_error_invalid`, `_nomem`, `_scan_terminated`,
  `_compiler`, `_db_version`, `_db_platform`, `_db_mode` (for example, a
  stream opened on a block-mode database), `_bad_align`, `_bad_alloc`,
  `_scratch_in_use`, `_arch`, `_insufficient_space` and `_unknown`.

- `vectorscan_error_nomem`: memory ran out, in Vectorscan, while the
  package collected the matches, or for PCRE2's match data.

- `vectorscan_error_invalid_utf8`: an element of the input is not valid
  UTF-8 and the patterns are matched as UTF-8 (a pattern has
  [HS_FLAG_UTF8](https://pedrobtz.github.io/vectorscan/reference/vectorscan-constants.md)
  or starts with `(*UTF8)` or `(*UTF)`, the database's flags are
  unknown, or the call is
  [`hs_capture()`](https://pedrobtz.github.io/vectorscan/reference/hs_capture.md)).
  Nothing is scanned. The condition has fields `index` (every invalid
  element) and `byte` (the 1-based position of the first invalid byte in
  the first of them), and its message names the one-line ways to make
  those elements `NA` or to repair them.

- `vectorscan_error_input_length`: input longer than a scan can take (a
  raw vector over 2^32 - 1 bytes, or a character vector over
  `.Machine$integer.max` elements for the verbs).

- `vectorscan_error_invalid_handle`: a database, stream or capture
  pattern whose native pointer is gone (restored by
  [`readRDS()`](https://rdrr.io/r/base/readRDS.html) or
  [`load()`](https://rdrr.io/r/base/load.html)); compile or load it
  again.

- `vectorscan_error_file`:
  [`hs_save()`](https://pedrobtz.github.io/vectorscan/reference/hs_save.md),
  [`hs_load()`](https://pedrobtz.github.io/vectorscan/reference/hs_load.md)
  or
  [`hs_read_patterns()`](https://pedrobtz.github.io/vectorscan/reference/hs_read_patterns.md)
  cannot read or write the file, or it is not a valid database file; the
  field `path` names it.

- `vectorscan_error_pattern_file`: a line of a pattern file cannot be
  read; the field `line` is its line number.

- `vectorscan_error_unavailable`: the build has no Vectorscan (or, for
  [`hs_capture()`](https://pedrobtz.github.io/vectorscan/reference/hs_capture.md),
  no PCRE2).

An error raised inside a match callback is not wrapped: the scan stops
and the callback's own condition is re-raised, with its class and
message. Its warnings and messages are signaled again after the scan. An
interrupt or a restart out of a callback is signaled as
`vectorscan_interrupt`, which inherits from `interrupt` and is not a
`vectorscan_error` (see the Callbacks section of
[`hs_scan()`](https://pedrobtz.github.io/vectorscan/reference/hs_scan.md)).

## Examples

``` r
if (hs_available()) {
  err <- tryCatch(hs_compile("a(b"), vectorscan_error_compile = function(e) e)
  err$expression
  err$reason
}
#> [1] "Missing close parenthesis for group started at index 1."
```
