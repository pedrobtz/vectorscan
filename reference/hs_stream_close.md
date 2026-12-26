# Close a stream

Close a stream

## Usage

``` r
hs_stream_close(stream, callback = NULL, context = NULL)
```

## Arguments

- stream:

  An open `hs_stream`.

- callback:

  Optional function called as `callback(id, from, to, flags, context)`.
  Return `TRUE` to stop scanning.

- context:

  Optional object passed to `callback`.

## Value

A data frame of matches found while closing when `callback` is `NULL`;
otherwise the number of callback invocations, invisibly.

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
