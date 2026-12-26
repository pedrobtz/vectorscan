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
  db <- hs_database()
  hs_compile(db, "foo")
  hs_scan(db, "foo")
}
#>   id from to flags
#> 1  0   NA  3     0
```
