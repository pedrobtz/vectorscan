# Scan a stream chunk

Scan a stream chunk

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

  Optional function called as `callback(id, from, to, flags, context)`.
  Return `TRUE` to stop scanning.

- context:

  Optional object passed to `callback`.

## Value

A data frame of matches when `callback` is `NULL`; otherwise the number
of callback invocations, invisibly.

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
