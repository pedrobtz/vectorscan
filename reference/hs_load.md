# Load a serialized database

Reads files written by
[`hs_save()`](https://pedrobtz.github.io/vectorscan/reference/hs_save.md),
and also plain Vectorscan or Hyperscan serialized databases (for which
`from` and the mode behave as described in
[`hs_deserialize()`](https://pedrobtz.github.io/vectorscan/reference/hs_deserialize.md)).

## Usage

``` r
hs_load(path)
```

## Arguments

- path:

  File path to read. A file that cannot be read, or a `VSCANRDB` file
  with a damaged header, gives an error of class
  `vectorscan_error_file`.

## Value

A compiled `hs_database` object, without expressions or pattern names:
its matches are labeled by id.

## Details

The file is trusted input, as for
[`hs_deserialize()`](https://pedrobtz.github.io/vectorscan/reference/hs_deserialize.md):
see its section "Trusted input only". The `VSCANRDB` header is checked,
and its pattern ids and flags are read as written; its mode must be one
the database can have.

## Examples

``` r
if (hs_available()) {
  path <- tempfile()
  hs_save(hs_compile(c(greeting = "hel+o", number = "[0-9]+")), path)
  db <- hs_load(path)
  # The names are not saved: matches are labeled by id.
  hs_match(db, "hello 42")
  unlink(path)
}
```
