# Scan a stream chunk

A callback that stops the scan, by returning `TRUE` or by an error or an
interrupt, ends the stream: Vectorscan scans nothing more on it, so a
later `hs_stream_scan()` fails with an error of class
`vectorscan_error_scan_terminated`, and
[`hs_stream_close()`](https://pedrobtz.github.io/vectorscan/reference/hs_stream_close.md)
frees it and returns no matches.
[`print()`](https://rdrr.io/r/base/print.html) shows such a stream as
stopped. So does a scan whose matches could not be kept for lack of
memory.

## Usage

``` r
hs_stream_scan(stream, data, callback = NULL, context = NULL)
```

## Arguments

- stream:

  An open `hs_stream`.

- data:

  A raw vector or string, scanned and checked as in
  [`hs_scan()`](https://pedrobtz.github.io/vectorscan/reference/hs_scan.md).

- callback:

  Optional function called as `callback(id, from, to, flags, context)`
  for each match. Return `TRUE` (a single `TRUE`) to stop scanning; any
  other value, `NULL`, `NA` and `1` included, continues. See
  "Callbacks".

- context:

  Optional object passed to `callback` as it is, never evaluated: a
  symbol or a call arrives as itself.

## Value

As for
[`hs_scan()`](https://pedrobtz.github.io/vectorscan/reference/hs_scan.md),
with offsets counted from the start of the stream; `from` is also `NA`
for a start beyond the database's start-of-match horizon.

## Repeated matches

A match that ends at the end of a chunk can be reported twice, by the
call that scans that chunk and again by the next call that scans data,
when the pattern can also end there through `\b`, `\B` or a multi-line
`$` (#60, upstream VectorCamp/vectorscan#452): `c|c\b` on `"c"` then
`" x"`, for example. The repeat has the same `id` and `to`, and is
passed on as Vectorscan reports it, to a callback too. To drop it, keep
the earlier calls' matches whose `to` is the offset where this chunk
starts, and skip a match here with the same `id` and `to`.
[`hs_stream_close()`](https://pedrobtz.github.io/vectorscan/reference/hs_stream_close.md)
can repeat a match too.

## Callbacks

The callback runs inside Vectorscan's scan, where the caller's condition
handlers and restarts cannot be reached directly, so what it raises is
passed on once the scan has returned:

- an error stops the scan and is re-raised as it was, with its class;

- warnings and messages do not stop it, and are signaled again, in the
  order they were raised, so
  [`suppressWarnings()`](https://rdrr.io/r/base/warning.html),
  [`withCallingHandlers()`](https://rdrr.io/r/base/conditions.html) and
  the like around the scan see them, after the scan rather than while it
  runs;

- an interrupt, or a restart such as `invokeRestart("abort")`, stops the
  scan and is signaled as a condition of class `vectorscan_interrupt`,
  which inherits from `interrupt`; unhandled, it returns to the top
  level as an interrupt does.

Other conditions (from
[`signalCondition()`](https://rdrr.io/r/base/conditions.html)) and
restarts set up around the scan are not seen from inside the callback.

## Examples

``` r
if (hs_available()) {
  db <- hs_database(HS_MODE_STREAM)
  hs_compile(db, "foo.*bar")
  stream <- hs_stream_open(db)
  hs_stream_scan(stream, "foo and ")
  # A match can span chunks; `to` counts from the start of the stream.
  hs_stream_scan(stream, "then bar")
  hs_stream_close(stream)
}
#> [1] id    from  to    flags
#> <0 rows> (or 0-length row.names)
```
