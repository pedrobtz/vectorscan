# Close a stream

Reports the matches that are only known at the end of the stream (a
pattern anchored with `$`, say) and frees the stream. A stream a
callback stopped (see
[`hs_stream_scan()`](https://pedrobtz.github.io/vectorscan/reference/hs_stream_scan.md))
has none to report: closing it only frees it. A close that fails, as one
called from a callback of a scan on the same database does
(`vectorscan_error_scratch_in_use`), leaves the stream open, so a later
close still works.

## Usage

``` r
hs_stream_close(stream, callback = NULL, context = NULL)
```

## Arguments

- stream:

  An open `hs_stream`.

- callback:

  Optional function called as `callback(id, from, to, flags, context)`
  for each match found at the end of the stream. Return `TRUE` (a single
  `TRUE`) to report no more; any other value continues. The stream is
  freed either way.

- context:

  Optional object passed to `callback` as it is, never evaluated: a
  symbol or a call arrives as itself.

## Value

As for
[`hs_stream_scan()`](https://pedrobtz.github.io/vectorscan/reference/hs_stream_scan.md),
for the matches found while closing.

## Repeated matches

Closing can report again a match that
[`hs_stream_scan()`](https://pedrobtz.github.io/vectorscan/reference/hs_stream_scan.md)
already returned, when it ends at the end of the stream, or one byte
before a final newline, and the pattern can also end there through `$`,
`\z`, `\Z` or `\b` (#60, upstream VectorCamp/vectorscan#452): `c|c$` on
`"c"`, or `^ERROR.*$` with
[HS_FLAG_MULTILINE](https://pedrobtz.github.io/vectorscan/reference/vectorscan-constants.md)
on a log that ends in a newline. The repeat has the same `id` and `to`,
and is passed on as Vectorscan reports it, to a callback too. To get
block mode's matches, drop the rows here whose `id` and `to` appear
among the scans' matches. Under
[HS_FLAG_SOM_LEFTMOST](https://pedrobtz.github.io/vectorscan/reference/vectorscan-constants.md)
the copies can have different starts, and the smaller is block mode's:
`c|bc$` on `"bc"` gives `from = 1` in the scan and `from = 0` here.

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
  # A match anchored to the end is only known when the stream closes.
  hs_compile(db, "bar$")
  stream <- hs_stream_open(db)
  hs_stream_scan(stream, "foobar")
  hs_stream_close(stream)
}
#>   id from to flags
#> 1  0   NA  6     0
```
