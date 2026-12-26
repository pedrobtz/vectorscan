# Scan one block of data

Scan one block of data

## Usage

``` r
hs_scan(database, data, callback = NULL, context = NULL)
```

## Arguments

- database:

  A compiled block-mode `hs_database`.

- data:

  A raw vector or string. A string is scanned as its UTF-8 bytes (a
  `"bytes"` string as its bytes); when a pattern has
  [HS_FLAG_UTF8](https://pedrobtz.github.io/vectorscan/reference/vectorscan-constants.md),
  invalid UTF-8 in it is an error of class
  `vectorscan_error_invalid_utf8`, as for the
  [verbs](https://pedrobtz.github.io/vectorscan/reference/hs_verbs.md).
  A raw vector is scanned as it is, unchecked.

- callback:

  Optional function called as `callback(id, from, to, flags, context)`
  for each match. Return `TRUE` (a single `TRUE`) to stop scanning; any
  other value, `NULL`, `NA` and `1` included, continues. See
  "Callbacks".

- context:

  Optional object passed to `callback` as it is, never evaluated: a
  symbol or a call arrives as itself.

## Value

Without `callback`, a data frame with one row per match and columns `id`
(the pattern's id), `from` (the zero-based byte offset at which the
match starts: `NA` unless every pattern with that id was compiled with
[HS_FLAG_SOM_LEFTMOST](https://pedrobtz.github.io/vectorscan/reference/vectorscan-constants.md)),
`to` (the offset just past its end) and `flags` (Vectorscan's match
flags, always 0). With `callback`, the number of callback invocations,
invisibly.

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
  db <- hs_database()
  hs_compile(db, "foo")
  hs_scan(db, "foo")

  # Stop at the first match
  hs_scan(db, "foo foo", callback = function(id, from, to, flags, context) {
    TRUE
  })
}
```
