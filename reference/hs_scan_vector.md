# Scan vectored data

Scan vectored data

## Usage

``` r
hs_scan_vector(database, data, callback = NULL, context = NULL)
```

## Arguments

- database:

  A compiled block-mode `hs_database`.

- data:

  A raw vector, character vector, or list of raw vectors/strings.
  Strings are scanned and checked as in
  [`hs_scan()`](https://pedrobtz.github.io/vectorscan/reference/hs_scan.md).
  Zero blocks ([`character()`](https://rdrr.io/r/base/character.html),
  [`list()`](https://rdrr.io/r/base/list.html)) are scanned as empty
  input.

- callback:

  Optional function called as `callback(id, from, to, flags, context)`
  for each match. Return `TRUE` (a single `TRUE`) to stop scanning; any
  other value, `NULL`, `NA` and `1` included, continues. See
  "Callbacks".

- context:

  Optional object passed to `callback` as it is, never evaluated: a
  symbol or a call arrives as itself.

## Value

The same as
[`hs_scan()`](https://pedrobtz.github.io/vectorscan/reference/hs_scan.md);
offsets count from the start of the first block, as if the blocks were
concatenated.

## Repeated matches

Vectorscan can report a match more than once in vectored mode where
block mode reports it once (#60, upstream VectorCamp/vectorscan#452). It
happens when the match ends at the end of a block, or one byte before a
final newline, and the pattern can also end there through `$`, `\z`,
`\Z`, `\b` or `\B`: `c|c$` on `"c"`, or `e$` with
[HS_FLAG_MULTILINE](https://pedrobtz.github.io/vectorscan/reference/vectorscan-constants.md)
on `"e\n"`, for example. The copies have the same `id` and `to`. The
package passes each one on as Vectorscan reports it, to a callback as
well as in the data frame.

To get block mode's matches, use
`m <- m[order(m$from), ]; m[!duplicated(m[c("id", "to")]), ]`. The sort
matters only under
[HS_FLAG_SOM_LEFTMOST](https://pedrobtz.github.io/vectorscan/reference/vectorscan-constants.md),
where the copies can have different starts and the smaller is block
mode's. Patterns that share an id can make block mode itself report an
`id` and `to` twice, and the recipe drops those too.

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
  db <- hs_database(HS_MODE_VECTORED)
  hs_compile(db, "foobar")
  hs_scan_vector(db, c("foo", "bar"))
}
#>   id from to flags
#> 1  0   NA  6     0
```
